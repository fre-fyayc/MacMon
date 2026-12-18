import MacMonKit
import SwiftUI

/// One number and its bar, as a row draws it. Equatable on what is drawn.
struct MetricCell: Equatable {
    let text: String
    let bar: CGFloat
    let load: LoadLevel
}

/// How the app shows each metric. The columns, the sort menu, the panel
/// switch, and the rows all loop over `SortKey.allCases`, so a new metric
/// is one case in MacMonKit plus its title and text here.
extension SortKey {
    var title: String {
        switch self {
        case .cpu: "CPU"
        case .memory: "Memory"
        case .gpu: "GPU"
        }
    }

    /// ⌘1, ⌘2, ⌘3: View > Sort by.
    var shortcut: KeyEquivalent { KeyEquivalent(Character("\(SortKey.allCases.firstIndex(of: self)! + 1)")) }

    func text(_ value: Double?) -> String {
        switch self {
        case .cpu, .gpu: Format.cpu(value)
        case .memory: value.map { Format.memory(UInt64($0)) } ?? "–"
        }
    }

    func cell(_ app: AppGroup, memoryTotal: UInt64) -> MetricCell {
        let value = value(of: app)
        return MetricCell(text: text(value), bar: Meter.points(fraction(value, memoryTotal: memoryTotal)),
                          load: load(of: app, memoryTotal: memoryTotal))
    }

    /// Process rows stay calm: no load colors.
    func cell(_ process: ProcessSample, memoryTotal: UInt64) -> MetricCell {
        let value = value(of: process)
        return MetricCell(text: text(value), bar: Meter.points(fraction(value, memoryTotal: memoryTotal)), load: .normal)
    }

    /// "CPU 12,4 %, Memory 2,0 GB, GPU –" for VoiceOver.
    static func spoken(_ cells: [MetricCell]) -> String {
        zip(allCases, cells).map { "\($0.title) \($1.text)" }.joined(separator: ", ")
    }
}
