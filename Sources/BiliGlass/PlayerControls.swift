import AVKit
import SwiftUI

struct VideoSurfaceClickTarget: View {
  let playback: Playback
  let isFullscreen: Bool
  var isLocked: Bool = false
  let onSingleTap: () -> Void
  let onPinchFullscreen: (Bool) -> Void
  let onSwipeBack: () -> Void
  var onLockedTap: () -> Void = {}
  var onInteraction: () -> Void = {}
  @AppStorage("doubleTapSideSeek") private var doubleTapSideSeek = true

  private var detailsTitle: String { playback.showsDetails ? "隐藏播放详情" : "播放详情" }

  var body: some View {
    VideoClickRegion(
      playback: playback,
      isFullscreen: isFullscreen,
      isLocked: isLocked,
      onSingleTap: onSingleTap,
      onDoubleTap: handleDoubleTap,
      onPinchFullscreen: onPinchFullscreen,
      onSwipeBack: onSwipeBack,
      onLockedTap: onLockedTap,
      onInteraction: onInteraction,
      detailsTitle: detailsTitle,
      onDetails: toggleDetails
    )
      .accessibilityLabel("视频画面")
      .accessibilityAction(named: Text("播放或暂停")) {
        onInteraction()
        playback.togglePlayback()
      }
      .accessibilityAction(named: Text(detailsTitle), toggleDetails)
  }

  private func toggleDetails() {
    onInteraction()
    playback.showsDetails.toggle()
  }

  private func handleDoubleTap(_ xRatio: Double) {
    onInteraction()
    playback.focusPlayer()
    if doubleTapSideSeek, xRatio < 0.30 || xRatio > 0.70 {
      let dur = playback.durationSeconds
      let pos = playback.positionSeconds.isFinite ? max(0, playback.positionSeconds) : 0
      if xRatio < 0.30 {
        let target = max(0, pos - 10)
        playback.seek(to: target)
        playback.feedback.show("快退 10 秒", symbol: "gobackward.10", duration: .milliseconds(800))
      } else {
        let target = (dur.isFinite && dur > 0) ? min(dur, pos + 10) : pos + 10
        playback.seek(to: target)
        playback.feedback.show("快进 10 秒", symbol: "goforward.10", duration: .milliseconds(800))
      }
      return
    }
    let willPlay = !playback.wantsPlayback
    playback.togglePlayback()
    playback.feedback.show(
      willPlay ? "播放" : "暂停",
      symbol: willPlay ? "play.fill" : "pause.fill",
      duration: .milliseconds(800)
    )
  }
}

private struct VideoClickRegion: NSViewRepresentable {
  let playback: Playback
  let isFullscreen: Bool
  var isLocked: Bool
  var onSingleTap: () -> Void
  var onDoubleTap: (Double) -> Void
  var onPinchFullscreen: (Bool) -> Void
  var onSwipeBack: () -> Void
  var onLockedTap: () -> Void
  var onInteraction: () -> Void
  var detailsTitle: String
  var onDetails: () -> Void
  func makeNSView(context: Context) -> ClickView { ClickView(frame: .zero) }
  func updateNSView(_ view: ClickView, context: Context) {
    view.playback = playback
    view.isFullscreen = isFullscreen
    view.isLocked = isLocked
    view.onSingleTap = onSingleTap
    view.onDoubleTap = onDoubleTap
    view.onPinchFullscreen = onPinchFullscreen
    view.onSwipeBack = onSwipeBack
    view.onLockedTap = onLockedTap
    view.onInteraction = onInteraction
    view.detailsTitle = detailsTitle
    view.onDetails = onDetails
  }

  final class ClickView: NSView {
    private enum DragMode { case none, seek, brightness, volume, back }
    weak var playback: Playback?
    var isFullscreen = false
    var isLocked = false
    var onSingleTap: (() -> Void)?
    var onDoubleTap: ((Double) -> Void)?
    var onPinchFullscreen: ((Bool) -> Void)?
    var onSwipeBack: (() -> Void)?
    var onLockedTap: (() -> Void)?
    var onInteraction: (() -> Void)?
    var detailsTitle = ""
    var onDetails: (() -> Void)?
    private var tracksPrimaryClick = false
    private var dragStart: NSPoint = .zero
    private var dragMode: DragMode = .none
    private var startPosition: Double = 0
    private var startDuration: Double = 0
    private var startBrightness: Double = 1
    private var startVolume: Float = 1
    private var pendingSeekTarget: Double?
    private var lastBackDeltaX: CGFloat = 0
    private var longPressWorkItem: DispatchWorkItem?
    private var singleTapWorkItem: DispatchWorkItem?
    private var didLongPress = false
    private var didRightBoost = false
    private var pinchDelta: CGFloat = 0
    private var pinchTriggered = false

    private func detailsMenu() -> NSMenu {
      let menu = NSMenu()
      let item = NSMenuItem(title: detailsTitle, action: #selector(toggleDetails), keyEquivalent: "")
      item.target = self
      menu.addItem(item)
      return menu
    }

    override func menu(for event: NSEvent) -> NSMenu? { nil }

    override func rightMouseDown(with event: NSEvent) {
      if isLocked { onLockedTap?(); return }
      longPressWorkItem?.cancel()
      longPressWorkItem = nil
      singleTapWorkItem?.cancel()
      singleTapWorkItem = nil
      didRightBoost = false
      guard let playback else { return }
      if playback.beginTemporarySpeed() {
        didRightBoost = true
        playback.feedback.update(
          "\(Double(playback.temporarySpeed).formatted())× 倍速播放中",
          symbol: "forward.fill",
          duration: .seconds(60)
        )
      }
    }

    override func rightMouseUp(with event: NSEvent) {
      if didRightBoost {
        didRightBoost = false
        playback?.endTemporarySpeed()
        playback?.feedback.clear()
      }
    }

    @objc private func toggleDetails() { onDetails?() }

    private static func formatClock(_ seconds: Double) -> String {
      let value = Int(max(0, seconds))
      return value >= 3600
        ? String(format: "%d:%02d:%02d", value / 3600, value / 60 % 60, value % 60)
        : String(format: "%d:%02d", value / 60, value % 60)
    }

    override func magnify(with event: NSEvent) {
      if isLocked { return }
      switch event.phase {
      case .began:
        pinchDelta = event.magnification
        pinchTriggered = false
      case .changed:
        pinchDelta += event.magnification
        guard !pinchTriggered else { return }
        if !isFullscreen, pinchDelta > 0.18 {
          pinchTriggered = true
          onInteraction?()
          onPinchFullscreen?(true)
        } else if isFullscreen, pinchDelta < -0.18 {
          pinchTriggered = true
          onInteraction?()
          onPinchFullscreen?(false)
        }
      case .ended, .cancelled:
        pinchDelta = 0
        pinchTriggered = false
      default:
        break
      }
    }

    override func mouseDown(with event: NSEvent) {
      if isLocked {
        tracksPrimaryClick = true
        dragMode = .none
        return
      }
      longPressWorkItem?.cancel()
      longPressWorkItem = nil
      didLongPress = false
      tracksPrimaryClick = !event.modifierFlags.contains(.control)
      dragMode = .none
      pendingSeekTarget = nil
      lastBackDeltaX = 0
      if !tracksPrimaryClick {
        NSMenu.popUpContextMenu(detailsMenu(), with: event, for: self)
        return
      }
      dragStart = convert(event.locationInWindow, from: nil)
      if let playback {
        let pos = playback.positionSeconds
        let dur = playback.durationSeconds
        startPosition = pos.isFinite ? max(0, pos) : 0
        startDuration = dur.isFinite ? max(0, dur) : 0
        startBrightness = playback.videoBrightness
        startVolume = playback.muted ? 0 : playback.volume
      }
      let safeVertical = dragStart.y >= 24 && dragStart.y <= bounds.height - 24
      if safeVertical {
        let work = DispatchWorkItem { [weak self] in
          guard let self, self.dragMode == .none, self.tracksPrimaryClick, let playback = self.playback else { return }
          if playback.beginTemporarySpeed() {
            self.didLongPress = true
            self.tracksPrimaryClick = false
            self.singleTapWorkItem?.cancel()
            self.singleTapWorkItem = nil
            playback.feedback.update(
              "\(Double(playback.temporarySpeed).formatted())× 倍速播放中",
              symbol: "forward.fill",
              duration: .seconds(60)
            )
          }
        }
        longPressWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.32, execute: work)
      }
    }

    override func mouseDragged(with event: NSEvent) {
      if isLocked { return }
      guard !didLongPress else { return }
      guard let playback else { tracksPrimaryClick = false; return }
      let point = convert(event.locationInWindow, from: nil)
      let dx = point.x - dragStart.x
      let dy = point.y - dragStart.y
      if dragMode == .none {
        guard hypot(dx, dy) >= 14 else { return }
        longPressWorkItem?.cancel()
        longPressWorkItem = nil
        singleTapWorkItem?.cancel()
        singleTapWorkItem = nil
        tracksPrimaryClick = false
        onInteraction?()
        if abs(dx) >= abs(dy) {
          if dragStart.x <= 28, dx > 0 {
            dragMode = .back
          } else {
            dragMode = .seek
          }
        } else {
          // Guard top & bottom 24pt edges against accidental triggers from menu bar / Dock swipes.
          guard dragStart.y >= 24, dragStart.y <= bounds.height - 24 else { return }
          dragMode = dragStart.x < bounds.width * 0.5 ? .brightness : .volume
        }
      }
      switch dragMode {
      case .back:
        lastBackDeltaX = max(0, dx)
        let threshold: CGFloat = 65
        let ready = lastBackDeltaX >= threshold
        let title = ready
          ? (isFullscreen ? "松手退出全屏" : "松手返回主界面")
          : (isFullscreen ? "右滑退出全屏" : "右滑返回主界面")
        playback.feedback.update(
          title,
          symbol: "chevron.left.circle.fill",
          progress: Double(min(1, lastBackDeltaX / threshold)),
          duration: .seconds(5)
        )
      case .seek:
        guard startDuration > 0 else { return }
        let width = max(160, Double(bounds.width))
        let span = min(max(startDuration * 0.35, 60), 180)
        let delta = (Double(dx) / width) * span
        let target = min(startDuration, max(0, startPosition + delta))
        pendingSeekTarget = target
        let offsetSeconds = Int((target - startPosition).rounded())
        let sign = offsetSeconds >= 0 ? "+" : ""
        let symbol = offsetSeconds >= 0 ? "goforward" : "gobackward"
        playback.feedback.update(
          "\(Self.formatClock(target)) / \(Self.formatClock(startDuration)) (\(sign)\(offsetSeconds)s)",
          symbol: symbol,
          progress: target / startDuration,
          duration: .seconds(5)
        )
      case .brightness:
        let height = max(120, Double(bounds.height) * 0.65)
        let target = min(1.0, max(0.15, startBrightness + Double(dy) / height))
        playback.setVideoBrightness(target)
        let percent = Int((target * 100).rounded())
        let symbol = target < 0.5 ? "sun.min.fill" : "sun.max.fill"
        playback.feedback.update("亮度 \(percent)%", symbol: symbol, progress: target, duration: .seconds(5))
      case .volume:
        let height = max(120, Double(bounds.height) * 0.65)
        let target = Float(min(1.0, max(0.0, Double(startVolume) + Double(dy) / height)))
        playback.setVolume(target)
        let percent = Int((target * 100).rounded())
        let symbol = target == 0 ? "speaker.slash.fill" : target < 0.5 ? "speaker.wave.1.fill" : "speaker.wave.3.fill"
        playback.feedback.update("音量 \(percent)%", symbol: symbol, progress: Double(target), duration: .seconds(5))
      case .none:
        break
      }
    }

    override func mouseUp(with event: NSEvent) {
      longPressWorkItem?.cancel()
      longPressWorkItem = nil
      if didLongPress {
        didLongPress = false
        tracksPrimaryClick = false
        playback?.endTemporarySpeed()
        playback?.feedback.clear()
        return
      }
      let activeMode = dragMode
      let targetSeek = pendingSeekTarget
      let backDelta = lastBackDeltaX
      dragMode = .none
      pendingSeekTarget = nil
      lastBackDeltaX = 0
      defer { tracksPrimaryClick = false }
      if activeMode != .none {
        if activeMode == .back {
          playback?.feedback.clear()
          if backDelta >= 65 { onSwipeBack?() }
        } else if activeMode == .seek, let targetSeek, let playback {
          playback.focusPlayer()
          playback.seek(to: targetSeek)
          let offsetSeconds = Int((targetSeek - startPosition).rounded())
          let sign = offsetSeconds >= 0 ? "+" : ""
          let symbol = offsetSeconds >= 0 ? "goforward" : "gobackward"
          playback.feedback.update(
            "\(Self.formatClock(targetSeek)) / \(Self.formatClock(startDuration)) (\(sign)\(offsetSeconds)s)",
            symbol: symbol,
            progress: startDuration > 0 ? targetSeek / startDuration : nil,
            duration: .milliseconds(900)
          )
        } else if let playback, let notice = playback.feedback.notice {
          playback.feedback.update(notice.title, symbol: notice.symbol, progress: notice.progress, duration: .milliseconds(900))
        }
        return
      }
      let location = convert(event.locationInWindow, from: nil)
      guard tracksPrimaryClick, bounds.contains(location) else { return }
      if isLocked {
        onLockedTap?()
        return
      }
      if event.clickCount >= 2 {
        singleTapWorkItem?.cancel()
        singleTapWorkItem = nil
        let xRatio = Double(location.x / max(1, bounds.width))
        onDoubleTap?(xRatio)
      } else {
        singleTapWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
          self?.onSingleTap?()
        }
        singleTapWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22, execute: work)
      }
    }
  }
}

struct InlinePlaybackSurface: View {
  @Bindable var store: Store
  let isInlineVisible: Bool
  let controlsScrollMiniPlayer: Bool
  var usesCompactControls = false
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
  @State private var keyboardControlsVisible = false
  @State private var keyboardRecentlyUsed = false
  @State private var lastKeyboardUse = ContinuousClock.now
  @State private var pointerInVideo = false
  @State private var pointerInControls = false
  @State private var recentlyMoved = false
  @State private var lastMovement = ContinuousClock.now
  @State private var touchControlsVisible = false
  @State private var lastTouchControls = ContinuousClock.now
  @State private var adjustingPlayback = false
  @State private var danmakuManager = false
  @State private var danmakuSettings = false
  @State private var controlsHeight: CGFloat = 0

  private var controlsVisible: Bool {
    isInlineVisible && !store.fullscreen.isPresented
      && (voiceOverEnabled || keyboardControlsVisible || keyboardRecentlyUsed || touchControlsVisible
        || adjustingPlayback || danmakuManager || danmakuSettings
        || (pointerInVideo && (recentlyMoved || pointerInControls)))
  }

  var body: some View {
    @Bindable var dm = store.danmaku
    let playback = store.playback
    let toggleFullscreen = { store.fullscreen.open(store: store) }
    ZStack {
      NativePlayer(playback: playback, items: dm.items, enabled: dm.enabled,
        isInlineVisible: isInlineVisible, controlsScrollMiniPlayer: controlsScrollMiniPlayer,
        toggleFullscreen: toggleFullscreen, toggleDanmaku: { dm.enabled.toggle() },
        keyboardInteraction: { lastKeyboardUse = .now; keyboardRecentlyUsed = true })
      if playback.videoBrightness < 0.999 {
        Color.black.opacity(max(0, min(0.85, 1 - playback.videoBrightness)))
          .allowsHitTesting(false)
      }
      if isInlineVisible {
        VideoSurfaceClickTarget(
          playback: playback,
          isFullscreen: false,
          onSingleTap: {
            if controlsVisible {
              touchControlsVisible = false
              recentlyMoved = false
              keyboardControlsVisible = false
            } else {
              lastTouchControls = .now
              touchControlsVisible = true
            }
          },
          onPinchFullscreen: { enter in
            if enter { toggleFullscreen() }
          },
          onSwipeBack: { store.leavePlayer() }
        )
          .focusable(interactions: .activate)
          .accessibilityHint("按回车显示或隐藏播放控件")
          .onKeyPress(.return) {
            keyboardControlsVisible.toggle()
            return .handled
          }
      }
      PlaybackStatusOverlay(playback: playback)
      if isInlineVisible && !store.fullscreen.isPresented {
        PlaybackFeedbackOverlay(feedback: playback.feedback)
      }
      SubtitleOverlay(extras: store.extras, playback: playback,
        bottomInset: controlsVisible ? controlsHeight + 8 : 18)
      if playback.isBoosting {
        Label(playback.boostLabel, systemImage: "forward.fill").font(.callout).padding(10)
          .appGlassEffect(.regular, in: .capsule).padding(16)
          .frame(maxHeight: .infinity, alignment: .top).colorScheme(.dark).allowsHitTesting(false)
      }
    }
    .background(.black)
    .overlay(alignment: .topLeading) {
      Button { store.leavePlayer() } label: {
        Image(systemName: "chevron.left")
          .font(.title2.weight(.semibold))
          .frame(width: 44, height: 44)
      }
      .buttonStyle(.plain)
      .foregroundStyle(.white)
      .background(.black.opacity(0.58), in: .circle)
      .overlay { Circle().strokeBorder(.white.opacity(0.2)).allowsHitTesting(false) }
      .padding(14)
      .help("返回主界面")
      .accessibilityLabel("返回主界面")
      .opacity(controlsVisible ? 1 : 0)
      .allowsHitTesting(controlsVisible)
      .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: controlsVisible)
    }
    .overlay(alignment: .bottom) {
      PlayerControls(playback: playback, toggleFullscreen: toggleFullscreen, extras: store.extras,
        onEditingChanged: { adjustingPlayback = $0 },
        nextAction: store.hasNextVideo ? { store.playNext() } : nil) {
        if !usesCompactControls {
          PlaybackOptionsControls(store: store,
            onSettingsPresentationChange: { danmakuSettings = $0 },
            onShowDanmakuList: { danmakuManager = true })
        }
      }
        .interfaceFade(usesCompactControls)
        .padding(10)
        .background {
          LinearGradient(colors: [.clear, .black.opacity(0.74)], startPoint: .top, endPoint: .bottom)
            .padding(.top, -28).allowsHitTesting(false)
        }
        .environment(\.colorScheme, .dark)
        .onHover { pointerInControls = $0 }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { controlsHeight = $0 }
        .opacity(controlsVisible ? 1 : 0)
        .allowsHitTesting(controlsVisible)
        .accessibilityHidden(!controlsVisible)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: controlsVisible)
    }
    .overlay {
      PlaybackDetailsOverlay(playback: playback, bottomInset: controlsVisible ? controlsHeight : 12)
    }
    .clipShape(.rect(cornerRadius: AppLayout.mediaRadius))
    .onContinuousHover { phase in
      switch phase {
      case .active:
        keyboardControlsVisible = false
        pointerInVideo = true
        recentlyMoved = true
        lastMovement = .now
      case .ended:
        pointerInVideo = false
        recentlyMoved = false
      }
    }
    .task(id: recentlyMoved) {
      guard recentlyMoved else { return }
      do {
        while ContinuousClock.now < lastMovement.advanced(by: .seconds(3)) {
          try await Task.sleep(until: lastMovement.advanced(by: .seconds(3)), clock: .continuous)
        }
        recentlyMoved = false
      } catch {}
    }
    .task(id: touchControlsVisible) {
      guard touchControlsVisible else { return }
      do {
        while ContinuousClock.now < lastTouchControls.advanced(by: .seconds(3.5)) {
          try await Task.sleep(until: lastTouchControls.advanced(by: .seconds(3.5)), clock: .continuous)
        }
        if !adjustingPlayback && !danmakuManager && !danmakuSettings {
          touchControlsVisible = false
        }
      } catch {}
    }
    .sheet(isPresented: $danmakuManager) { DanmakuManagement(store: store) }
    .task(id: keyboardRecentlyUsed) {
      guard keyboardRecentlyUsed else { return }
      do {
        while ContinuousClock.now < lastKeyboardUse.advanced(by: .seconds(3)) {
          try await Task.sleep(until: lastKeyboardUse.advanced(by: .seconds(3)), clock: .continuous)
        }
        keyboardRecentlyUsed = false
      } catch { }
    }
    .onChange(of: usesCompactControls) { _, compact in
      if compact { danmakuSettings = false }
    }
  }
}

/// Shared options move below the video when the inline seek bar needs more room.
struct PlaybackOptionsControls: View {
  @Bindable var store: Store
  var onSettingsPresentationChange: ((Bool) -> Void)?
  var onShowDanmakuList: (() -> Void)?
  var body: some View {
    HStack(spacing: 10) {
      Toggle("弹幕", isOn: $store.danmaku.enabled).toggleStyle(.switch).fixedSize()
        .onChange(of: store.danmaku.enabled) { _, enabled in
          UserDefaults.standard.set(enabled, forKey: "danmakuEnabled")
        }
      DanmakuSettingsButton(onPresentationChange: onSettingsPresentationChange,
        onShowList: onShowDanmakuList)
      PlaybackQualityMenu(store: store)
      PlaybackSpeedMenu(playback: store.playback)
    }.buttonStyle(.pointerGlass).fixedSize(horizontal: true, vertical: false)
  }
}

struct PlayerControls<AdditionalControls: View>: View {
  let playback: Playback
  var fullscreen = false
  var toggleFullscreen: (() -> Void)?
  var extras: VideoExtras? = nil
  var onEditingChanged: ((Bool) -> Void)?
  var nextAction: (() -> Void)?
  @ViewBuilder var additionalControls: () -> AdditionalControls
  @State private var dragging = false
  @State private var position = 0.0
  @State private var hoverTime: Double?
  @State private var sliderWidth = 1.0
  @State private var showingVolume = false
  var body: some View {
    Group {
      let player = playback.player
      let rawDuration = playback.durationSeconds
      let duration = rawDuration.isFinite ? max(0, rawDuration) : 0
      let rawTime = playback.positionSeconds
      let current = rawTime.isFinite ? max(0, rawTime) : 0
      VStack(spacing: 8) {
        BufferedSeekSlider(
          value: Binding(
            get: { dragging ? position : min(current, duration) },
            set: { value in
              position = value
              // Keyboard and accessibility changes do not always emit a drag
              // phase. Commit them immediately instead of snapping back.
              if !dragging { playback.seek(to: value) }
            }), duration: duration, buffered: playback.bufferedRanges,
          enabled: duration > 0 && !playback.loading
        ) { editing in
          dragging = editing
          onEditingChanged?(editing)
          if !editing {
            playback.focusPlayer()
            player.seek(
              to: CMTime(seconds: min(duration, max(0, position)), preferredTimescale: 600),
              toleranceBefore: .zero, toleranceAfter: CMTime(seconds: 0.1, preferredTimescale: 600))
          }
        }.frame(minWidth: 80, maxWidth: .infinity, minHeight: 34)
          .contentShape(.rect)
          .onGeometryChange(for: Double.self) { $0.size.width } action: { sliderWidth = max(1, $0) }
          .onContinuousHover { phase in
            if case .active(let point) = phase { hoverTime = SeekPreviewGeometry.time(pointer: point.x, duration: duration, width: sliderWidth) } else { hoverTime = nil }
          }
          .overlay(alignment: .bottomLeading) {
            if let shots = extras?.shots, let time = dragging ? position : hoverTime {
              VideoPreview(shots: shots, time: time).offset(x: SeekPreviewGeometry.origin(time: time, duration: duration, width: sliderWidth), y: -28)
            }
          }
        HStack(spacing: 12) {
          Button { playback.focusPlayer(); playback.togglePlayback() } label: {
            Image(systemName: playback.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 16, weight: .semibold)).frame(width: 28, height: 28)
          }.help(playback.isPlaying ? "暂停" : "播放")
            .accessibilityLabel(playback.isPlaying ? "暂停" : "播放")
          if let nextAction {
            Button(action: nextAction) { Image(systemName: "forward.end").font(.system(size: 16, weight: .medium)).frame(width: 28, height: 28) }
              .help("下一集").accessibilityLabel("下一集")
          }
          Text("\(clock(dragging ? position : current)) / \(clock(duration))")
            .font(.callout.monospacedDigit()).foregroundStyle(.secondary).fixedSize()
            .padding(.leading, 4)
          Spacer(minLength: 6)
          additionalControls()
          Button { showingVolume.toggle() } label: {
            Image(systemName: playback.muted || playback.volume == 0 ? "speaker.slash" : "speaker.wave.2").font(.system(size: 16, weight: .medium)).frame(width: 28, height: 28)
          }.help("音量").accessibilityLabel("音量")
            .popover(isPresented: $showingVolume) {
              Slider(value: Binding(get: { Double(playback.volume) }, set: { playback.setVolume(Float($0)) }), in: 0...1)
                .labelsHidden().accessibilityLabel("音量").frame(width: 180).padding(18)
            }
          if let toggleFullscreen {
            Button(action: toggleFullscreen) {
              Image(systemName: fullscreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right").font(.system(size: 16, weight: .medium)).frame(width: 28, height: 28)
            }.help(fullscreen ? "退出全屏" : "全屏播放")
              .accessibilityLabel(fullscreen ? "退出全屏" : "全屏播放")
          }
        }.toolbarButtons()
      }.padding(.horizontal, 14).padding(.top, 8).padding(.bottom, 10)
        .background(.black.opacity(0.68), in: .rect(cornerRadius: AppLayout.itemRadius))
        .overlay { RoundedRectangle(cornerRadius: AppLayout.itemRadius).strokeBorder(.white.opacity(0.14)).allowsHitTesting(false) }
    }.onAppear { position = playback.positionSeconds }
      .onChange(of: playback.positionSeconds) { _, value in if !dragging { position = value } }
      .onChange(of: showingVolume) { _, showing in onEditingChanged?(showing) }
      .onChange(of: playback.generation) { dragging = false; position = 0; onEditingChanged?(false) }
  }
  private func clock(_ seconds: Double) -> String {
    let value = Int(max(0, seconds))
    return value >= 3600
      ? String(format: "%d:%02d:%02d", value / 3600, value / 60 % 60, value % 60)
      : String(format: "%d:%02d", value / 60, value % 60)
  }
}

struct PlaybackQualityMenu: View {
  @Bindable var store: Store
  var body: some View {
    if let streams = store.playback.streams {
      Menu {
        ForEach(Array(Set(streams.videos.map(\.id))).sorted(by: >), id: \.self) { quality in
          Button {
            store.playback.selectQuality(quality, api: store.api)
          } label: {
            if quality == store.playback.selectedQuality {
              Label(streams.names[quality] ?? String(quality), systemImage: "checkmark")
            } else {
              Text(streams.names[quality] ?? String(quality))
            }
          }
        }
      } label: {
        Text(streams.names[store.playback.selectedQuality] ?? "清晰度").foregroundStyle(.primary)
      }.tint(.primary).fixedSize(horizontal: true, vertical: false)
        .help("清晰度").accessibilityLabel("清晰度")
    }
  }
}

struct PlaybackSpeedMenu: View {
  let playback: Playback
  var body: some View {
    Menu {
      ForEach(PlayerKeyboard.speedChoices, id: \.self) { rate in
        Button { playback.setSpeed(Float(rate)) } label: {
          if Float(rate) == playback.speed {
            Label("\(rate.formatted())×", systemImage: "checkmark")
          } else {
            Text("\(rate.formatted())×")
          }
        }
      }
    } label: {
      Text("\(Double(playback.speed).formatted())×").foregroundStyle(.primary)
    }.tint(.primary).fixedSize(horizontal: true, vertical: false)
      .help("播放速度").accessibilityLabel("播放速度")
  }
}

enum SeekPreviewGeometry {
  static func time(pointer: Double, duration: Double, width: Double) -> Double {
    guard pointer.isFinite, duration.isFinite, width.isFinite, duration > 0, width > 16 else { return 0 }
    return min(1, max(0, (pointer - 8) / (width - 16))) * duration
  }
  static func origin(time: Double, duration: Double, width: Double, previewWidth: Double = 172) -> Double {
    guard time.isFinite, duration.isFinite, width.isFinite, duration > 0 else { return 0 }
    let x = min(1, max(0, time / duration)) * max(0, width - 16) + 8
    return max(0, min(max(0, width - previewWidth), x - previewWidth / 2))
  }
}
