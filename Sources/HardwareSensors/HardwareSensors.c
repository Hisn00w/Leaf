#include "HardwareSensors.h"

#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOKitLib.h>
#include <IOKit/storage/nvme/NVMeSMARTLibExternal.h>
#include <math.h>
#include <pthread.h>
#include <signal.h>
#include <string.h>
#include <sys/time.h>
#include <unistd.h>

// The HID event API that reports Apple Silicon NAND temperatures is not in the
// public SDK headers, so the few entry points we need are declared here.
typedef struct __IOHIDEventSystemClient *IOHIDEventSystemClientRef;
typedef struct __IOHIDServiceClient *IOHIDServiceClientRef;
typedef struct __IOHIDEvent *IOHIDEventRef;

extern IOHIDEventSystemClientRef IOHIDEventSystemClientCreate(CFAllocatorRef allocator);
extern void IOHIDEventSystemClientSetMatching(IOHIDEventSystemClientRef client, CFDictionaryRef matching);
extern CFArrayRef IOHIDEventSystemClientCopyServices(IOHIDEventSystemClientRef client);
extern CFTypeRef IOHIDServiceClientCopyProperty(IOHIDServiceClientRef service, CFStringRef key);
extern IOHIDEventRef IOHIDServiceClientCopyEvent(IOHIDServiceClientRef service, int64_t type, int32_t matching, int64_t options);
extern double IOHIDEventGetFloatValue(IOHIDEventRef event, int32_t field);

enum {
    kFWHIDEventTypeTemperature = 15,
    kFWGetKeyInfo = 9,
    kFWReadBytes = 5,
    kFWWriteBytes = 6,
    kFWSMCMethod = 2
};

typedef struct {
    uint8_t major;
    uint8_t minor;
    uint8_t build;
    uint8_t reserved;
    uint16_t release;
} FWVersion;

typedef struct {
    uint16_t version;
    uint16_t length;
    uint32_t cpu_limit;
    uint32_t gpu_limit;
    uint32_t memory_limit;
} FWPowerLimit;

typedef struct {
    uint32_t data_size;
    uint32_t data_type;
    uint8_t attributes;
} FWKeyInfo;

typedef struct {
    uint32_t key;
    FWVersion version;
    uint16_t power_limit_size;
    FWPowerLimit power_limit;
    FWKeyInfo key_info;
    uint8_t result;
    uint8_t status;
    uint8_t data8;
    uint32_t data32;
    uint8_t bytes[32];
} FWSMCParameters;

typedef struct {
    uint32_t data_type;
    uint32_t data_size;
    uint8_t bytes[32];
} FWValue;

static io_connect_t g_connection = IO_OBJECT_NULL;
static pthread_mutex_t g_smc_lock = PTHREAD_MUTEX_INITIALIZER;

static uint32_t four_character_code(const char key[4]) {
    return ((uint32_t)(uint8_t)key[0] << 24)
        | ((uint32_t)(uint8_t)key[1] << 16)
        | ((uint32_t)(uint8_t)key[2] << 8)
        | (uint32_t)(uint8_t)key[3];
}

static int smc_call(FWSMCParameters *input, FWSMCParameters *output) {
    size_t output_size = sizeof(*output);
    return IOConnectCallStructMethod(
        g_connection,
        kFWSMCMethod,
        input,
        sizeof(*input),
        output,
        &output_size
    );
}

static int open_smc(void) {
    if (g_connection != IO_OBJECT_NULL) return KERN_SUCCESS;
    mach_port_t master_port = kIOMainPortDefault;
    io_service_t service = IOServiceGetMatchingService(
        master_port,
        IOServiceMatching("AppleSMC")
    );
    if (service == IO_OBJECT_NULL) return KERN_FAILURE;
    kern_return_t result = IOServiceOpen(service, mach_task_self(), 0, &g_connection);
    IOObjectRelease(service);
    return result;
}

static void close_smc(void) {
    if (g_connection == IO_OBJECT_NULL) return;
    IOServiceClose(g_connection);
    g_connection = IO_OBJECT_NULL;
}

static int read_value(const char key[4], FWValue *value) {
    if (g_connection == IO_OBJECT_NULL || value == NULL) return KERN_INVALID_ARGUMENT;
    FWSMCParameters input = {0};
    FWSMCParameters output = {0};
    input.key = four_character_code(key);
    input.data8 = kFWGetKeyInfo;
    int result = smc_call(&input, &output);
    if (result != KERN_SUCCESS) return result;
    if (output.result != 0) return 0x10000 | output.result;

    input.key_info = output.key_info;
    input.data8 = kFWReadBytes;
    result = smc_call(&input, &output);
    if (result != KERN_SUCCESS) return result;
    if (output.result != 0) return 0x10000 | output.result;

    value->data_type = input.key_info.data_type;
    value->data_size = input.key_info.data_size;
    memcpy(value->bytes, output.bytes, sizeof(value->bytes));
    return KERN_SUCCESS;
}

static int write_bytes(const char key[4], const uint8_t *payload, uint32_t payload_size) {
    FWSMCParameters input = {0};
    FWSMCParameters output = {0};
    input.key = four_character_code(key);
    input.data8 = kFWGetKeyInfo;
    int result = smc_call(&input, &output);
    if (result != KERN_SUCCESS) return result;
    if (output.result != 0) return 0x10000 | output.result;
    uint32_t size = output.key_info.data_size;
    if (size == 0 || size > sizeof(input.bytes)) return KERN_INVALID_ARGUMENT;

    input.key_info = output.key_info;
    input.data8 = kFWWriteBytes;
    memset(input.bytes, 0, sizeof(input.bytes));
    uint32_t copy_size = payload_size < size ? payload_size : size;
    if (payload != NULL && copy_size > 0) memcpy(input.bytes, payload, copy_size);
    result = smc_call(&input, &output);
    if (result != KERN_SUCCESS) return result;
    if (output.result != 0) return 0x10000 | output.result;
    return KERN_SUCCESS;
}

static int key_readable(const char key[4]) {
    FWValue value = {0};
    return read_value(key, &value) == KERN_SUCCESS;
}

static double monotonic_seconds(void) {
    struct timeval time_value;
    gettimeofday(&time_value, NULL);
    return (double)time_value.tv_sec + (double)time_value.tv_usec / 1000000.0;
}

static int read_rpm(const char key[4], int *rpm) {
    FWValue value = {0};
    if (read_value(key, &value) != KERN_SUCCESS || value.data_size > sizeof(value.bytes)) return 0;
    double decoded = -1;
    if (value.data_size == 4) {
        float raw = 0;
        memcpy(&raw, value.bytes, sizeof(raw));
        if (isfinite(raw)) decoded = round(raw);
    } else if (value.data_size == 2) {
        uint16_t raw = ((uint16_t)value.bytes[0] << 8) | value.bytes[1];
        decoded = (double)raw / 4.0;
    }
    if (!isfinite(decoded) || decoded < 0 || decoded > 100000) return 0;
    *rpm = (int)decoded;
    return 1;
}

static int read_temperature(const char key[4], double *temperature) {
    uint32_t float_type = four_character_code("flt ");
    uint32_t fixed_type = four_character_code("sp78");
    for (int attempt = 0; attempt < 3; attempt++) {
        FWValue value = {0};
        int read_result = read_value(key, &value);
        if (read_result != KERN_SUCCESS || value.data_size > sizeof(value.bytes)) {
            usleep(1000);
            continue;
        }
        double decoded = NAN;
        if (value.data_type == float_type && value.data_size >= 4) {
            float raw = 0;
            memcpy(&raw, value.bytes, sizeof(raw));
            decoded = raw;
        } else if (value.data_type == fixed_type && value.data_size >= 2) {
            int16_t raw = (int16_t)(((uint16_t)value.bytes[0] << 8) | value.bytes[1]);
            decoded = (double)raw / 256.0;
        }
        if (!isfinite(decoded) || decoded < 10 || decoded > 120) return 0;
        *temperature = decoded;
        return 1;
    }
    return 0;
}

static int average_temperature(const char (*keys)[4], size_t count, double *value) {    double total = 0;
    size_t samples = 0;
    for (size_t index = 0; index < count; index++) {
        double reading = 0;
        if (read_temperature(keys[index], &reading)) {
            total += reading;
            samples++;
        }
    }
    if (samples == 0) return 0;
    *value = total / (double)samples;
    return 1;
}

// Decodes a power rail reported in watts. Apple Silicon SMC publishes these as
// "flt "; older Intel Macs use the same type for PSTR. Values outside
// 0...1000 W are treated as unavailable instead of being shown as real data.
static int read_power(const char key[4], double *watts) {
    FWValue value = {0};
    if (read_value(key, &value) != KERN_SUCCESS || value.data_size > sizeof(value.bytes)) return 0;
    uint32_t float_type = four_character_code("flt ");
    double decoded = NAN;
    if (value.data_type == float_type && value.data_size >= 4) {
        float raw = 0;
        memcpy(&raw, value.bytes, sizeof(raw));
        decoded = raw;
    }
    if (!isfinite(decoded) || decoded < 0 || decoded > 1000) return 0;
    *watts = decoded;
    return 1;
}

#if defined(__arm64__)
static IOHIDEventSystemClientRef g_nand_client = NULL;
static CFMutableArrayRef g_nand_services = NULL;

static void discard_nand_sensors(void) {
    if (g_nand_services != NULL) CFRelease(g_nand_services);
    if (g_nand_client != NULL) CFRelease(g_nand_client);
    g_nand_services = NULL;
    g_nand_client = NULL;
}

static int discover_nand_sensors(void) {
    int32_t usage_page_value = 0xff00;
    int32_t usage_value = 0x0005;
    CFNumberRef usage_page = CFNumberCreate(kCFAllocatorDefault, kCFNumberSInt32Type, &usage_page_value);
    CFNumberRef usage = CFNumberCreate(kCFAllocatorDefault, kCFNumberSInt32Type, &usage_value);
    if (usage_page == NULL || usage == NULL) {
        if (usage_page != NULL) CFRelease(usage_page);
        if (usage != NULL) CFRelease(usage);
        return 0;
    }
    const void *keys[] = { CFSTR("PrimaryUsagePage"), CFSTR("PrimaryUsage") };
    const void *values[] = { usage_page, usage };
    CFDictionaryRef matching = CFDictionaryCreate(kCFAllocatorDefault, keys, values, 2,
                                                  &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    CFRelease(usage_page);
    CFRelease(usage);
    if (matching == NULL) return 0;

    IOHIDEventSystemClientRef client = IOHIDEventSystemClientCreate(kCFAllocatorDefault);
    if (client == NULL) {
        CFRelease(matching);
        return 0;
    }
    IOHIDEventSystemClientSetMatching(client, matching);
    CFRelease(matching);

    CFArrayRef services = IOHIDEventSystemClientCopyServices(client);
    if (services == NULL) {
        CFRelease(client);
        return 0;
    }
    CFMutableArrayRef sensors = CFArrayCreateMutable(kCFAllocatorDefault, 0, &kCFTypeArrayCallBacks);
    CFIndex service_count = CFArrayGetCount(services);
    for (CFIndex index = 0; sensors != NULL && index < service_count; index++) {
        IOHIDServiceClientRef service = (IOHIDServiceClientRef)CFArrayGetValueAtIndex(services, index);
        CFTypeRef product = IOHIDServiceClientCopyProperty(service, CFSTR("Product"));
        int is_nand = product != NULL
            && CFGetTypeID(product) == CFStringGetTypeID()
            && CFStringHasPrefix((CFStringRef)product, CFSTR("NAND CH"));
        if (product != NULL) CFRelease(product);
        if (is_nand) CFArrayAppendValue(sensors, service);
    }
    CFRelease(services);
    if (sensors == NULL || CFArrayGetCount(sensors) == 0) {
        if (sensors != NULL) CFRelease(sensors);
        CFRelease(client);
        return 0;
    }
    g_nand_client = client;
    g_nand_services = sensors;
    return 1;
}
#endif

static int nand_temperature(double *temperature) {
#if !defined(__arm64__)
    return 0;
#else
    if (g_nand_services == NULL && !discover_nand_sensors()) return 0;
    double total = 0;
    CFIndex count = 0;
    CFIndex service_count = CFArrayGetCount(g_nand_services);
    for (CFIndex index = 0; index < service_count; index++) {
        IOHIDServiceClientRef service = (IOHIDServiceClientRef)CFArrayGetValueAtIndex(g_nand_services, index);
        IOHIDEventRef event = IOHIDServiceClientCopyEvent(service, kFWHIDEventTypeTemperature, 0, 0);
        if (event == NULL) continue;
        double celsius = IOHIDEventGetFloatValue(event, kFWHIDEventTypeTemperature << 16);
        CFRelease(event);
        if (celsius >= 10 && celsius <= 120) {
            total += celsius;
            count++;
        }
    }
    if (count == 0) {
        discard_nand_sensors();
        return 0;
    }
    *temperature = total / (double)count;
    return 1;
#endif
}

static int nvme_temperature(double *temperature) {
    CFMutableDictionaryRef matching = IOServiceMatching("IOBlockStorageDevice");
    if (matching == NULL) return 0;
    CFDictionarySetValue(matching, CFSTR(kIOPropertyNVMeSMARTCapableKey), kCFBooleanTrue);
    io_iterator_t iterator = IO_OBJECT_NULL;
    if (IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) != KERN_SUCCESS) return 0;

    int found = 0;
    io_service_t service = IO_OBJECT_NULL;
    while (!found && (service = IOIteratorNext(iterator)) != IO_OBJECT_NULL) {
        IOCFPlugInInterface **plugin = NULL;
        SInt32 score = 0;
        if (IOCreatePlugInInterfaceForService(service, kIONVMeSMARTUserClientTypeID, kIOCFPlugInInterfaceID, &plugin, &score) == KERN_SUCCESS
            && plugin != NULL) {
            IONVMeSMARTInterface **interface = NULL;
            if ((*plugin)->QueryInterface(plugin, CFUUIDGetUUIDBytes(kIONVMeSMARTInterfaceID), (LPVOID *)&interface) == S_OK
                && interface != NULL) {
                NVMeSMARTData smart = {0};
                if ((*interface)->SMARTReadData(interface, &smart) == KERN_SUCCESS) {
                    double celsius = (double)smart.TEMPERATURE - 273.15;
                    if (celsius >= 10 && celsius <= 120) {
                        *temperature = celsius;
                        found = 1;
                    }
                }
                (*interface)->Release(interface);
            }
            (*plugin)->Release(plugin);
        }
        IOObjectRelease(service);
    }
    IOObjectRelease(iterator);
    return found;
}

int fw_read_ssd_temperature(double *temperature) {
    if (temperature == NULL) return 0;
    if (nand_temperature(temperature)) return 1;
    if (nvme_temperature(temperature)) return 1;
    return 0;
}

int fw_read_hardware_snapshot(FWHardwareSnapshot *snapshot) {
    if (snapshot == NULL) return KERN_INVALID_ARGUMENT;
    pthread_mutex_lock(&g_smc_lock);
    memset(snapshot, 0, sizeof(*snapshot));
    int result = open_smc();
    if (result != KERN_SUCCESS) {
        pthread_mutex_unlock(&g_smc_lock);
        return result;
    }

    static const char cpu_keys[][4] = {
        "Tp09", "Tp0D", "Tp0T", "Tp01", "Tp05", "Tp0H", "Tp0L", "Tp0P",
        "Tp0X", "Tp0b", "TC0P", "TC0D", "TC0E", "TC0F", "TC0H"
    };
    static const char gpu_keys[][4] = {
        "Tg0D", "Tg0P", "Tg0T", "Tg0f", "Tg0j", "TG0D", "TG0P", "TGDD", "TCGC"
    };
    static const char ssd_keys[][4] = {
        "TH0A", "TH0B", "TH0C", "TH0P", "TH0V", "TH1A", "TH1B", "TH1C",
        "TH1P", "TH1V", "TH2A", "TH2B", "TH2C", "TH2P", "TH2V", "TH3A",
        "TH3B", "TH3C", "TH3P", "TH3V"
    };
    // Apple Silicon no longer publishes a battery "Temperature" key in the
    // AppleSmartBattery registry, so the pack sensors are read from SMC.
    static const char battery_keys[][4] = {
        "TB0T", "TB1T", "TB2T", "TB0a", "TB0b"
    };
    snapshot->has_cpu_temperature = average_temperature(cpu_keys, sizeof(cpu_keys) / sizeof(cpu_keys[0]), &snapshot->cpu_temperature);
    snapshot->has_gpu_temperature = average_temperature(gpu_keys, sizeof(gpu_keys) / sizeof(gpu_keys[0]), &snapshot->gpu_temperature);
    if (average_temperature(ssd_keys, sizeof(ssd_keys) / sizeof(ssd_keys[0]), &snapshot->ssd_temperature)) {
        snapshot->has_ssd_temperature = 1;
    } else {
        double embedded = 0;
        if (fw_read_ssd_temperature(&embedded)) {
            snapshot->ssd_temperature = embedded;
            snapshot->has_ssd_temperature = 1;
        }
    }

    snapshot->has_battery_temperature = average_temperature(
        battery_keys,
        sizeof(battery_keys) / sizeof(battery_keys[0]),
        &snapshot->battery_temperature
    );
    snapshot->has_soc_power = read_power("PZC0", &snapshot->soc_power);
    snapshot->has_system_power = read_power("PSTR", &snapshot->system_power);

    FWValue count_value = {0};
    if (read_value("FNum", &count_value) == KERN_SUCCESS && count_value.data_size > 0) {        int count = count_value.bytes[0];
        if (count > 8) count = 8;
        for (int index = 0; index < count; index++) {
            char actual_key[4] = {'F', (char)('0' + index), 'A', 'c'};
            char minimum_key[4] = {'F', (char)('0' + index), 'M', 'n'};
            char maximum_key[4] = {'F', (char)('0' + index), 'M', 'x'};
            FWFanReading fan = {.index = index};
            if (!read_rpm(actual_key, &fan.current_rpm)) continue;
            read_rpm(minimum_key, &fan.minimum_rpm);
            read_rpm(maximum_key, &fan.maximum_rpm);
            snapshot->fans[snapshot->fan_count++] = fan;
        }
    }

    close_smc();
    pthread_mutex_unlock(&g_smc_lock);
    return KERN_SUCCESS;
}

static void mode_key(int index, int upper, char key[4]) {
    key[0] = 'F';
    key[1] = (char)('0' + index);
    key[2] = upper ? 'M' : 'm';
    key[3] = 'd';
}

static int write_rpm(const char key[4], double rpm) {
    if (!isfinite(rpm) || rpm < 0 || rpm > 16383) return KERN_INVALID_ARGUMENT;
    FWValue metadata = {0};
    if (read_value(key, &metadata) != KERN_SUCCESS) return KERN_FAILURE;
    uint8_t bytes[4] = {0};
    if (metadata.data_size == 4) {
        float raw = (float)rpm;
        memcpy(bytes, &raw, sizeof(raw));
    } else if (metadata.data_size == 2) {
        uint16_t raw = (uint16_t)(rpm * 4.0);
        bytes[0] = (uint8_t)(raw >> 8);
        bytes[1] = (uint8_t)(raw & 0xff);
    } else {
        return KERN_INVALID_ARGUMENT;
    }
    return write_bytes(key, bytes, metadata.data_size);
}

static int enable_manual(int index, int upper, int has_force_test) {
    char key[4];
    uint8_t enabled = 1;
    mode_key(index, upper, key);
    if (write_bytes(key, &enabled, 1) == KERN_SUCCESS) return FW_FAN_OK;
    if (!has_force_test) return FW_FAN_WRITE;

    char force_test[4] = {'F', 't', 's', 't'};
    if (write_bytes(force_test, &enabled, 1) != KERN_SUCCESS) return FW_FAN_WRITE;
    usleep(500000);
    double deadline = monotonic_seconds() + 10.0;
    while (monotonic_seconds() < deadline) {
        if (write_bytes(key, &enabled, 1) == KERN_SUCCESS) return FW_FAN_OK;
        usleep(100000);
    }
    return FW_FAN_UNLOCK;
}

static int restore_fans(int count, int mode, int has_force_test) {
    int first_error = FW_FAN_OK;
    uint8_t disabled = 0;
    char force_mask[4] = {'F', 'S', '!', ' '};
    for (int index = 0; index < count; index++) {
        if (mode == 1 || mode == 2) {
            char key[4];
            mode_key(index, mode == 2, key);
            if (write_bytes(key, &disabled, 1) != KERN_SUCCESS && first_error == FW_FAN_OK) first_error = FW_FAN_WRITE;
        }
        char target[4] = {'F', (char)('0' + index), 'T', 'g'};
        if (write_rpm(target, 0) != KERN_SUCCESS && first_error == FW_FAN_OK) first_error = FW_FAN_WRITE;
    }
    if (mode == 3) {
        uint8_t zeroes[2] = {0, 0};
        if (write_bytes(force_mask, zeroes, 2) != KERN_SUCCESS && first_error == FW_FAN_OK) first_error = FW_FAN_WRITE;
    }
    if (has_force_test) {
        char force_test[4] = {'F', 't', 's', 't'};
        if (write_bytes(force_test, &disabled, 1) != KERN_SUCCESS && first_error == FW_FAN_OK) first_error = FW_FAN_WRITE;
    }
    return first_error;
}

int fw_clamped_fan_rpm(int requested, int minimum, int maximum) {
    if (requested <= 0 || requested > 16383 || minimum < 0 ||
        maximum <= 0 || maximum > 16383 || minimum > maximum) return -1;
    return requested < minimum ? minimum : requested > maximum ? maximum : requested;
}

static int apply_fans(double fraction, int requested_rpm) {
    if (requested_rpm != -1 && (requested_rpm <= 0 || requested_rpm > 16383)) return FW_FAN_INVALID;
    pthread_mutex_lock(&g_smc_lock);
    if (open_smc() != KERN_SUCCESS) {
        pthread_mutex_unlock(&g_smc_lock);
        return FW_FAN_NO_SMC;
    }

    char lower[4];
    char upper[4];
    char force_mask[4] = {'F', 'S', '!', ' '};
    char force_test_key[4] = {'F', 't', 's', 't'};
    mode_key(0, 0, lower);
    mode_key(0, 1, upper);
    int mode = 0;
    if (key_readable(lower)) mode = 1;
    else if (key_readable(upper)) mode = 2;
    else if (key_readable(force_mask)) mode = 3;
    int has_force_test = key_readable(force_test_key);

    FWValue count_value = {0};
    int count = 0;
    if (read_value("FNum", &count_value) == KERN_SUCCESS && count_value.data_size > 0) {
        count = count_value.bytes[0];
    }
    if (count < 1 || count > 8) {
        close_smc();
        pthread_mutex_unlock(&g_smc_lock);
        return FW_FAN_NO_FANS;
    }
    if (mode == 0) {
        close_smc();
        pthread_mutex_unlock(&g_smc_lock);
        return FW_FAN_NO_MODE;
    }
    if (fraction < 0) {
        int result = restore_fans(count, mode, has_force_test);
        close_smc();
        pthread_mutex_unlock(&g_smc_lock);
        return result;
    }
    if (!isfinite(fraction) || fraction > 1) fraction = 1;
    if (fraction < 0) fraction = 0;

    int result = FW_FAN_OK;
    for (int index = 0; index < count; index++) {
        char minimum_key[4] = {'F', (char)('0' + index), 'M', 'n'};
        char maximum_key[4] = {'F', (char)('0' + index), 'M', 'x'};
        char target_key[4] = {'F', (char)('0' + index), 'T', 'g'};
        int minimum = 0;
        int maximum = 0;
        if (!read_rpm(minimum_key, &minimum) || !read_rpm(maximum_key, &maximum) ||
            minimum < 0 || maximum <= 0 || minimum > maximum || maximum > 16383) {
            result = FW_FAN_NO_FANS;
            break;
        }
        if (mode == 3) {
            FWValue mask_value = {0};
            uint16_t mask = 0;
            if (read_value(force_mask, &mask_value) != KERN_SUCCESS) {
                result = FW_FAN_WRITE;
                break;
            }
            if (mask_value.data_size >= 2) mask = ((uint16_t)mask_value.bytes[0] << 8) | mask_value.bytes[1];
            else mask = mask_value.bytes[0];
            mask |= (uint16_t)1 << (uint16_t)index;
            uint8_t encoded[2] = {(uint8_t)(mask >> 8), (uint8_t)(mask & 0xff)};
            if (write_bytes(force_mask, encoded, 2) != KERN_SUCCESS) {
                result = FW_FAN_WRITE;
                break;
            }
        } else {
            result = enable_manual(index, mode == 2, has_force_test);
            if (result != FW_FAN_OK) break;
        }
        double target = 0;
        if (requested_rpm > 0) {
            target = fw_clamped_fan_rpm(requested_rpm, minimum, maximum);
        } else if (fraction > 0) {
            target = round((double)maximum * fraction);
            if (target < minimum) target = minimum;
            if (target > maximum) target = maximum;
        }
        if (write_rpm(target_key, target) != KERN_SUCCESS) {
            result = FW_FAN_WRITE;
            break;
        }
    }
    if (result != FW_FAN_OK) restore_fans(count, mode, has_force_test);
    close_smc();
    pthread_mutex_unlock(&g_smc_lock);
    return result;
}

int fw_apply_fan_fraction(double fraction) {
    return apply_fans(fraction, -1);
}

int fw_apply_fan_rpm(int rpm) {
    if (rpm <= 0 || rpm > 16383) return FW_FAN_INVALID;
    return apply_fans(1, rpm);
}

static volatile sig_atomic_t g_fan_worker_stop = 0;
static void fan_worker_signal(int signal_number) { (void)signal_number; g_fan_worker_stop = 1; }
void fw_begin_fan_worker_signals(void) {
    g_fan_worker_stop = 0;
    signal(SIGTERM, fan_worker_signal);
    signal(SIGINT, fan_worker_signal);
    signal(SIGHUP, fan_worker_signal);
}
int fw_fan_worker_should_stop(void) { return g_fan_worker_stop != 0; }

int fw_hardware_fan_count(const FWHardwareSnapshot *snapshot) {
    return snapshot == NULL ? 0 : snapshot->fan_count;
}

FWFanReading fw_hardware_fan_at_index(const FWHardwareSnapshot *snapshot, int index) {
    FWFanReading empty = {0};
    if (snapshot == NULL || index < 0 || index >= snapshot->fan_count) return empty;
    return snapshot->fans[index];
}
