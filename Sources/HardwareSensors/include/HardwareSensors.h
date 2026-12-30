#ifndef FOREST_WATCH_HARDWARE_SENSORS_H
#define FOREST_WATCH_HARDWARE_SENSORS_H

#include <stdint.h>

typedef struct {
    int index;
    int current_rpm;
    int minimum_rpm;
    int maximum_rpm;
} FWFanReading;

typedef struct {
    int has_cpu_temperature;
    double cpu_temperature;
    int has_gpu_temperature;
    double gpu_temperature;
    int has_ssd_temperature;
    double ssd_temperature;
    int has_battery_temperature;
    double battery_temperature;
    // Watts. "PZC0" is the CPU-dominant SoC power rail (community evidence
    // shows it also reacts to GPU load); "PSTR" is whole-system power.
    int has_soc_power;
    double soc_power;
    int has_system_power;
    double system_power;
    int fan_count;
    FWFanReading fans[8];
} FWHardwareSnapshot;

int fw_read_hardware_snapshot(FWHardwareSnapshot *snapshot);
int fw_read_ssd_temperature(double *temperature);
int fw_hardware_fan_count(const FWHardwareSnapshot *snapshot);
FWFanReading fw_hardware_fan_at_index(const FWHardwareSnapshot *snapshot, int index);

// fraction < 0 returns every fan to system control.
// Otherwise fraction is 0...1 of each fan's reported maximum, clamped to its minimum.
// Follows the FanBar SMCFanDriver sequence: mode key, Ftst unlock, then target RPM.
enum {
    FW_FAN_OK = 0,
    FW_FAN_NO_SMC = 1,
    FW_FAN_NO_FANS = 2,
    FW_FAN_NO_MODE = 3,
    FW_FAN_UNLOCK = 4,
    FW_FAN_WRITE = 5,
    FW_FAN_INVALID = 6
};
int fw_apply_fan_fraction(double fraction);
// Explicit RPM is clamped independently for every fan. Zero/invalid targets
// are rejected; use a negative fraction to return to system control.
int fw_apply_fan_rpm(int rpm);
// Pure range validation, also used by the hardware writer. Returns -1 on error.
int fw_clamped_fan_rpm(int requested, int minimum, int maximum);
// Used only in the dedicated worker process, so SIGTERM can restore fans.
void fw_begin_fan_worker_signals(void);
int fw_fan_worker_should_stop(void);

#endif
