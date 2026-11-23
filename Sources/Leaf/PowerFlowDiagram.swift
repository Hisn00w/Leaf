import SwiftUI

struct PowerFlowAmounts: Equatable {
    var input: Double
    var intoBattery: Double
    var system: Double
    var pluggedIn: Bool
    var percentage: Int = 0

    var hasFlow: Bool { input > 0.2 }

    var loss: Double { max(0, input - intoBattery - system) }

    static func make(from reading: DeviceBatteryReading) -> PowerFlowAmounts {
        let batteryWatts = reading.batteryWatts ?? 0
        let systemLoad = reading.systemLoadWatts.map { max(0, $0) }
        if reading.powerSource == .adapter {
            let input = max(0, reading.adapterInputWatts ?? 0)
            if input > 0.2 {
                let intoBattery = max(0, batteryWatts)
                return PowerFlowAmounts(
                    input: input,
                    intoBattery: intoBattery,
                    system: systemLoad ?? max(0, input - intoBattery),
                    pluggedIn: true,
                    percentage: reading.percentage
                )
            }
        }
        let draw = max(systemLoad ?? 0, max(0, -batteryWatts))
        return PowerFlowAmounts(
            input: draw,
            intoBattery: 0,
            system: draw,
            pluggedIn: false,
            percentage: reading.percentage
        )
    }
}

enum PowerFlowSplit {
    /// Roughly how much of the live system load the CPU accounts for. The
    /// sub-split is an estimate: macOS does not publish per-part watts.
    static func cpuShare(cpuUsage: Double) -> Double {
        let usage = min(max(cpuUsage, 0), 1)
        return min(0.80, max(0.25, 0.25 + usage * 0.55))
    }
}

struct PowerFlowDiagram: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let amounts: PowerFlowAmounts
    let cpuUsage: Double
    var height: CGFloat = 176

    var body: some View {
        GeometryReader { proxy in
            let layout = PowerFlowLayout(size: proxy.size, amounts: amounts, cpuUsage: cpuUsage)
            ZStack(alignment: .topLeading) {
                ForEach(layout.ribbons) { ribbon in
                    FlowRibbonView(spec: ribbon, size: proxy.size, reduceMotion: reduceMotion)
                }
                ForEach(layout.nodes) { node in
                    FlowNode(spec: node)
                        .frame(width: node.frame.width, height: node.frame.height)
                        .offset(x: node.frame.minX, y: node.frame.minY)
                }
                ForEach(layout.labels) { label in
                    Text(label.text)
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .foregroundStyle(ForestPalette.ink)
                        .position(label.point)
                }
            }
        }
        .frame(height: height)
        .animation(reduceMotion ? nil : .smooth(duration: 0.6), value: amounts)
        .animation(reduceMotion ? nil : .smooth(duration: 0.6), value: cpuUsage)
        .overlay {
            if !amounts.hasFlow {
                Text(tr("暂无功率流动"))
                    .font(.system(size: 10))
                    .foregroundStyle(ForestPalette.secondaryInk)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var accessibilityText: String {
        String(
            format: tr("功率分配：输入 %@，系统 %@，充入电池 %@"),
            BatteryPowerFormat.watts(amounts.input),
            BatteryPowerFormat.watts(amounts.system),
            BatteryPowerFormat.watts(amounts.intoBattery)
        )
    }
}

private struct FlowRibbon: Shape {
    var start: CGRect
    var end: CGRect

    // Only the vertical edges interpolate: the x positions are layout anchors
    // that change with the canvas size, never with the wattage.
    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, CGFloat>> {
        get { .init(.init(start.minY, start.maxY), .init(end.minY, end.maxY)) }
        set {
            start = CGRect(
                x: start.minX,
                y: newValue.first.first,
                width: start.width,
                height: max(0, newValue.first.second - newValue.first.first)
            )
            end = CGRect(
                x: end.minX,
                y: newValue.second.first,
                width: end.width,
                height: max(0, newValue.second.second - newValue.second.first)
            )
        }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let startX = start.maxX
        let endX = end.minX
        let control = (startX + endX) / 2
        path.move(to: CGPoint(x: startX, y: start.minY))
        path.addCurve(
            to: CGPoint(x: endX, y: end.minY),
            control1: CGPoint(x: control, y: start.minY),
            control2: CGPoint(x: control, y: end.minY)
        )
        path.addLine(to: CGPoint(x: endX, y: end.maxY))
        path.addCurve(
            to: CGPoint(x: startX, y: start.maxY),
            control1: CGPoint(x: control, y: end.maxY),
            control2: CGPoint(x: control, y: start.maxY)
        )
        path.closeSubpath()
        return path
    }
}

/// A ribbon with a soft sheen drifting from source to destination. The drift
/// rate follows the wattage on the band, so a heavier load visibly moves
/// faster while light loads stay calm.
private struct FlowRibbonView: View {
    let spec: FlowRibbonSpec
    let size: CGSize
    let reduceMotion: Bool

    var body: some View {
        let shape = FlowRibbon(start: spec.start, end: spec.end)
        ZStack {
            shape.fill(LinearGradient(
                colors: [spec.leading.opacity(0.92), spec.trailing.opacity(0.46)],
                startPoint: .leading,
                endPoint: .trailing
            ))
            if !reduceMotion && spec.watts > 0.05 {
                TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
                    let phase = (context.date.timeIntervalSinceReferenceDate * FlowMotion.loopsPerSecond(forWatts: spec.watts))
                        .truncatingRemainder(dividingBy: 1)
                    shape.fill(FlowMotion.sheen(phase: phase))
                }
            }
        }
        .frame(width: size.width, height: size.height)
    }
}

private enum FlowMotion {
    /// Sheen passes per second. A 45 W stream tops out near one pass every
    /// three seconds; lighter loads drift more slowly.
    static func loopsPerSecond(forWatts watts: Double) -> Double {
        0.10 + min(max(watts, 0), 45) / 45 * 0.22
    }

    /// A transparent-edged highlight band sliding across the ribbon's unit
    /// space, so the loop restarts invisibly.
    static func sheen(phase: Double) -> LinearGradient {
        let leading = -1 + 2 * phase
        return LinearGradient(
            stops: [
                .init(color: .clear, location: 0),
                .init(color: Color.white.opacity(0.30), location: 0.45),
                .init(color: Color.white.opacity(0.30), location: 0.55),
                .init(color: .clear, location: 1)
            ],
            startPoint: UnitPoint(x: leading, y: 0.5),
            endPoint: UnitPoint(x: leading + 1, y: 0.5)
        )
    }
}

private struct FlowNode: View {
    let spec: FlowNodeSpec

    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: spec.symbol)
                .font(.system(size: spec.frame.height > 40 ? 17 : 13, weight: .medium))
                .foregroundStyle(spec.tint)
            if let caption = spec.caption {
                Text(caption)
                    .font(.system(size: 9, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(ForestPalette.secondaryInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(spec.tint.opacity(0.34), lineWidth: 1)
        }
        .accessibilityHidden(true)
    }
}

struct FlowNodeSpec: Identifiable {
    let id: String
    let frame: CGRect
    let symbol: String
    let caption: String?
    let tint: Color
}

struct FlowRibbonSpec: Identifiable {
    let id: String
    let start: CGRect
    let end: CGRect
    let leading: Color
    let trailing: Color
    let watts: Double
}

struct FlowLabelSpec: Identifiable {
    let id: String
    let text: String
    let point: CGPoint
}

struct PowerFlowLayout {
    let nodes: [FlowNodeSpec]
    let ribbons: [FlowRibbonSpec]
    let labels: [FlowLabelSpec]

    init(size: CGSize, amounts: PowerFlowAmounts, cpuUsage: Double) {
        let nodeWidth: CGFloat = 50
        let pillWidth: CGFloat = 44
        let middleX = max(nodeWidth + 34, size.width * 0.36)
        let rightX = max(middleX + nodeWidth + 40, size.width - pillWidth)

        let peak = max(amounts.input, amounts.system, amounts.intoBattery, 1)
        let unit = max(14, size.height - 34) * 0.66 / peak
        func band(_ watts: Double) -> CGFloat { max(4, CGFloat(max(0, watts)) * unit) }

        let showsBattery = amounts.pluggedIn && amounts.intoBattery > 0.05
        let batteryThickness = showsBattery ? band(amounts.intoBattery) : 0
        let systemThickness = band(amounts.system)

        let batteryHeight = max(batteryThickness + 18, 44)
        let systemHeight = max(systemThickness + 18, 44)
        let stackGap: CGFloat = 10

        let systemY: CGFloat
        let batteryY: CGFloat
        if showsBattery {
            let total = batteryHeight + systemHeight + stackGap
            let top = max(4, (size.height - total) / 2)
            batteryY = top
            systemY = top + batteryHeight + stackGap
        } else {
            batteryY = 0
            systemY = max(4, (size.height - systemHeight) / 2)
        }

        let batteryFrame = CGRect(x: middleX, y: batteryY, width: nodeWidth, height: batteryHeight)
        let systemFrame = CGRect(x: middleX, y: systemY, width: nodeWidth, height: systemHeight)

        /// The source node only needs to be tall enough to anchor the outgoing
        /// bands and its caption. Letting it span both child stacks made it
        /// dominate the diagram at every size, so cap it near the child heights.
        let sourceHeight = min(
            size.height - 8,
            max(showsBattery ? max(batteryHeight, systemHeight) + 28 : systemHeight + 16, 72)
        )
        let sourceFrame = CGRect(x: 0, y: (size.height - sourceHeight) / 2, width: nodeWidth, height: sourceHeight)

        var nodes: [FlowNodeSpec] = []
        var ribbons: [FlowRibbonSpec] = []
        var labels: [FlowLabelSpec] = []

        nodes.append(FlowNodeSpec(
            id: "source",
            frame: sourceFrame,
            symbol: amounts.pluggedIn
                ? "powerplug.fill"
                : BatterySymbols.symbol(percentage: amounts.percentage),
            caption: BatteryPowerFormat.watts(amounts.input),
            tint: amounts.pluggedIn ? ForestPalette.ember : ForestPalette.moss
        ))

        // Both streams leave the source as one adjacent pair, then fan out to
        // their own nodes. Sharing one origin is what makes the branch read as
        // a split of the adapter's input rather than two unrelated bands.
        let bandGap: CGFloat = showsBattery ? 8 : 0
        let bandTotal = batteryThickness + systemThickness + bandGap
        let bandTop = sourceFrame.midY - bandTotal / 2
        let batteryBand = CGRect(x: sourceFrame.maxX, y: bandTop, width: 0, height: batteryThickness)
        let systemBand = CGRect(
            x: sourceFrame.maxX,
            y: bandTop + batteryThickness + bandGap,
            width: 0,
            height: systemThickness
        )
        let batteryEndBand = CGRect(x: batteryFrame.minX, y: batteryFrame.midY - batteryThickness / 2, width: 0, height: batteryThickness)
        let systemEndBand = CGRect(x: systemFrame.minX, y: systemFrame.midY - systemThickness / 2, width: 0, height: systemThickness)

        let labelX = (sourceFrame.maxX + middleX) / 2 + 2
        let batteryLabelY = (batteryBand.midY + batteryEndBand.midY) / 2
        let systemLabelY = (systemBand.midY + systemEndBand.midY) / 2

        if showsBattery {
            nodes.append(FlowNodeSpec(id: "battery", frame: batteryFrame, symbol: "battery.100percent", caption: nil, tint: ForestPalette.moss))
            ribbons.append(FlowRibbonSpec(
                id: "source-battery",
                start: batteryBand,
                end: batteryEndBand,
                leading: ForestPalette.ember,
                trailing: ForestPalette.moss,
                watts: amounts.intoBattery
            ))
        }

        nodes.append(FlowNodeSpec(id: "system", frame: systemFrame, symbol: "laptopcomputer", caption: nil, tint: ForestPalette.sky))
        ribbons.append(FlowRibbonSpec(
            id: "source-system",
            start: systemBand,
            end: systemEndBand,
            leading: ForestPalette.ember,
            trailing: ForestPalette.sky,
            watts: amounts.system
        ))

        // Thin bands can sit almost on top of each other. Only label both when
        // the two readouts would not collide; otherwise keep the more useful one.
        // With a single stream the source node's caption already carries the
        // same wattage, so repeating it on the ribbon is noise.
        let labelsFit = abs(systemLabelY - batteryLabelY) >= 15
        if showsBattery && (labelsFit || amounts.intoBattery >= amounts.system) {
            labels.append(FlowLabelSpec(
                id: "battery-label",
                text: BatteryPowerFormat.watts(amounts.intoBattery),
                point: CGPoint(x: labelX, y: batteryLabelY)
            ))
        }
        if showsBattery && (labelsFit || amounts.system > amounts.intoBattery) {
            labels.append(FlowLabelSpec(
                id: "system-label",
                text: BatteryPowerFormat.watts(amounts.system),
                point: CGPoint(x: labelX, y: systemLabelY)
            ))
        }

        if amounts.system > 0.6 {
            let share = PowerFlowSplit.cpuShare(cpuUsage: cpuUsage)
            let cpuWatts = amounts.system * share
            let otherWatts = amounts.system - cpuWatts
            let cpuThickness = band(cpuWatts)
            let otherThickness = band(otherWatts)
            let childGap: CGFloat = 12
            let cpuHeight = max(24, cpuThickness + 12)
            let otherHeight = max(24, otherThickness + 12)
            let childTotal = cpuHeight + otherHeight + childGap
            let childTop = min(
                max(4, systemFrame.midY - childTotal / 2),
                max(4, size.height - childTotal - 4)
            )

            let cpuFrame = CGRect(x: rightX, y: childTop, width: pillWidth, height: cpuHeight)
            let otherFrame = CGRect(
                x: rightX,
                y: cpuFrame.maxY + childGap,
                width: pillWidth,
                height: otherHeight
            )

            nodes.append(FlowNodeSpec(id: "cpu", frame: cpuFrame, symbol: "cpu", caption: nil, tint: ForestPalette.sky))
            nodes.append(FlowNodeSpec(id: "other", frame: otherFrame, symbol: "ellipsis", caption: nil, tint: ForestPalette.secondaryInk))

            // Outgoing bands from the system node – anchored to the
            // incoming band's position so the split is seamless.
            ribbons.append(FlowRibbonSpec(
                id: "system-cpu",
                start: CGRect(x: systemFrame.maxX, y: systemEndBand.minY, width: 0, height: cpuThickness),
                end: CGRect(x: rightX, y: cpuFrame.midY - cpuThickness / 2, width: 0, height: cpuThickness),
                leading: ForestPalette.sky,
                trailing: ForestPalette.sky,
                watts: cpuWatts
            ))
            ribbons.append(FlowRibbonSpec(
                id: "system-other",
                start: CGRect(x: systemFrame.maxX, y: systemEndBand.maxY - otherThickness, width: 0, height: otherThickness),
                end: CGRect(x: rightX, y: otherFrame.midY - otherThickness / 2, width: 0, height: otherThickness),
                leading: ForestPalette.sky,
                trailing: ForestPalette.moss.opacity(0.7),
                watts: otherWatts
            ))

            labels.append(FlowLabelSpec(
                id: "cpu-label",
                text: BatteryPowerFormat.watts(cpuWatts),
                point: CGPoint(x: (systemFrame.maxX + rightX) / 2, y: cpuFrame.midY)
            ))
            labels.append(FlowLabelSpec(
                id: "other-label",
                text: BatteryPowerFormat.watts(otherWatts),
                point: CGPoint(x: (systemFrame.maxX + rightX) / 2, y: otherFrame.midY)
            ))
        }

        self.nodes = nodes
        self.ribbons = ribbons
        self.labels = labels
    }
}
