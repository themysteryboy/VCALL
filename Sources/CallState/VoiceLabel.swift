import Foundation

/// Only retain categories. No AX labels or other app text are returned to the UI.
public enum VoiceLabel: String, Sendable {
    case start = "开始语音"
    case stop = "结束语音"
    case voice = "语音候选"
    case dictation = "听写"

    public static func classify(_ labels: [String]) -> Self? {
        let text = labels.filter { $0.count <= 96 }.joined(separator: " ").lowercased()
        let key = text.filter { $0.isLetter }
        func matches(_ terms: [String]) -> Bool { terms.contains { key.contains($0) } }
        if matches(["dictat", "听写", "聽寫", "语音输入", "語音輸入", "转文字"]) { return .dictation }
        if matches(["stopvoice", "endvoice", "endcall", "hangup", "结束语音", "停止语音", "結束語音", "挂断"]) { return .stop }
        if matches(["startvoice", "startnewvoice", "openvoice", "开始语音", "開始語音", "开启语音", "开始新语音"]) { return .start }
        if matches(["voice", "语音", "語音", "gptlive", "waveform"]) { return .voice }
        return nil
    }
}
