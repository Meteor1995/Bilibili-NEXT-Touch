import AppKit
import SwiftUI

@MainActor @Observable final class PlaybackFeedback {
  struct Notice: Identifiable, Equatable {
    let id: UUID
    let title: String
    let symbol: String
    let progress: Double?
    init(id: UUID = UUID(), title: String, symbol: String, progress: Double? = nil) {
      self.id = id; self.title = title; self.symbol = symbol; self.progress = progress
    }
  }
  private(set) var notice: Notice?
  @ObservationIgnored private var dismissal: Task<Void, Never>?

  func show(_ title: String, symbol: String, progress: Double? = nil, duration: Duration = .milliseconds(1200)) {
    dismissal?.cancel()
    let current = Notice(title: title, symbol: symbol, progress: progress)
    notice = current
    scheduleDismiss(id: current.id, duration: duration)
  }

  func update(_ title: String, symbol: String, progress: Double? = nil, duration: Duration = .milliseconds(1200)) {
    dismissal?.cancel()
    let id = notice?.id ?? UUID()
    notice = Notice(id: id, title: title, symbol: symbol, progress: progress)
    scheduleDismiss(id: id, duration: duration)
  }

  private func scheduleDismiss(id: UUID, duration: Duration) {
    dismissal = Task { [weak self] in
      do {
        try await Task.sleep(for: duration)
        guard let self, self.notice?.id == id else { return }
        self.notice = nil
        self.dismissal = nil
      } catch { }
    }
  }

  func clear() {
    dismissal?.cancel(); dismissal = nil
    notice = nil
  }
  isolated deinit { dismissal?.cancel() }
}

struct PlaybackFeedbackOverlay: View {
  let feedback: PlaybackFeedback
  @AppStorage("interfaceAnimations") private var animations = true
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
  @State private var lastAnnouncement: ContinuousClock.Instant?
  var body: some View {
    ZStack {
      if let notice = feedback.notice {
        VStack(spacing: 8) {
          Label(notice.title, systemImage: notice.symbol)
            .font(.callout.weight(.medium)).monospacedDigit()
          if let progress = notice.progress {
            let clamped = min(1, max(0, progress))
            ZStack(alignment: .leading) {
              Capsule().fill(.white.opacity(0.22)).frame(width: 124, height: 4)
              Capsule().fill(.white.opacity(0.92)).frame(width: 124 * clamped, height: 4)
            }
          }
        }
        .padding(.horizontal, 18).padding(.vertical, 12)
        .appGlassEffect(.regular, in: .rect(cornerRadius: 18))
        .id(notice.id).transition(.opacity)
      }
    }.frame(maxWidth: .infinity, maxHeight: .infinity)
      .environment(\.colorScheme, .dark).foregroundStyle(.primary)
      .allowsHitTesting(false).accessibilityHidden(true)
      .animation(animations && !reduceMotion ? .easeOut(duration: 0.12) : nil, value: feedback.notice?.id)
      .onChange(of: feedback.notice?.id) {
        guard voiceOver, let notice = feedback.notice else { return }
        if let lastAnnouncement, lastAnnouncement.duration(to: .now) < .milliseconds(350) { return }
        lastAnnouncement = .now
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
          userInfo: [.announcement: notice.title, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
      }
  }
}
