import AVKit
import SwiftUI

let biliPink = Color(red: 0.86, green: 0.24, blue: 0.43)
struct RootView: View {
  @Bindable var store: Store
  @Environment(\.scenePhase) private var phase
  @FocusState private var searchFocused: Bool
  @State private var searchRequested = false
  @AppStorage("macSidebarVisible") private var sidebarVisible = true
  @AppStorage("macSidebarCollapseMode") private var sidebarMode = MacSidebarCollapseMode.icons
  @AppStorage("showNavigationMiniPlayer") private var navigationMiniPlayer = true
  @AppStorage("homeCardDensity") private var homeCardDensity = HomeCardDensity.comfortable
  @AppStorage("recommendationBlockedKeywords") private var blockedKeywords = ""
  private var compactSidebar: Bool { !sidebarVisible && sidebarMode == .icons }
  private var showsSidebar: Bool { sidebarVisible || sidebarMode == .icons }
  private var isPortraitOrNarrow: Bool { windowWidth < 780 }
  private var effectiveShowsSidebar: Bool { !isPortraitOrNarrow && showsSidebar }
  private var visibleSidebarWidth: CGFloat { effectiveShowsSidebar ? (compactSidebar ? AppLayout.compactSidebarWidth : AppLayout.sidebarWidth) : 0 }
  private var showsNavigationMiniPlayer: Bool { navigationMiniPlayer && store.showsMiniPlayer }
  private var shouldCollapseSearch: Bool { !store.showPlayer && windowWidth < 960 && !compactSearchExpanded && !searchFocused && store.query.isEmpty }
  private var navigation = NavigationCustomization()
  @State private var diagnosticChallenge: InteractionChallenge?
  @State private var headerLeadingFrame = CGRect.zero
  @State private var headerChannelsFrame = CGRect.zero
  @State private var headerRefreshFrame = CGRect.zero
  @State private var searchFieldFrame = CGRect.zero
  @State private var searchPanelFrame = CGRect.zero
  @State private var windowWidth: CGFloat = 1200
  @State private var compactSearchExpanded = false
  @State private var browseScrollOffset: CGFloat = 0
  @State private var pullRefreshTriggered = false
  private var windowContent: some View {
    ZStack {
      if !store.isAnyFullscreen { GlassBackdrop() }
      GeometryReader { viewport in
      VStack(spacing: 12) {
        topbar.padding(.leading, 80).padding(.top, AppLayout.mainToolbarTopInset)
        SidePanelLayout(panelWidth: visibleSidebarWidth, spacing: effectiveShowsSidebar ? 14 : 0, edge: .leading) {
          VStack(spacing: 12) {
            if let reason = store.loginUpgradeReason, !store.loginUpgradeDismissed {
              HStack(spacing: 12) {
                Image(systemName: "person.crop.circle.badge.exclamationmark")
                Text(reason.message).font(.callout).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button("重新登录") { store.login() }.buttonStyle(.appGlassProminent)
                Button("稍后") { store.loginUpgradeDismissed = true }.buttonStyle(.appGlassButton)
              }.padding(14).floatingGlass(AppLayout.panelRadius)
            }
            content.frame(maxWidth: .infinity, maxHeight: .infinity).clipped()
          }
          MacSidebar(store: store, preferences: navigation.preferences,
            availableHeight: max(0, viewport.size.height - AppLayout.mainHeaderHeight - 28))
            .frame(width: sidebarMode == .hidden ? AppLayout.sidebarWidth : nil)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing).clipped()
            .opacity(effectiveShowsSidebar ? 1 : 0)
            .allowsHitTesting(effectiveShowsSidebar).accessibilityHidden(!effectiveShowsSidebar)
        }.interfaceAnimation(visibleSidebarWidth, animation: InterfaceMotion.sidebar)
      }
        .padding(.horizontal, isPortraitOrNarrow ? 10 : 16).padding(.bottom, isPortraitOrNarrow ? 10 : 16)
        .opacity(store.isAnyFullscreen ? 0 : 1)
        .allowsHitTesting(!store.isAnyFullscreen)
        .accessibilityHidden(store.isAnyFullscreen)
        .onChange(of: viewport.size.width, initial: true) { _, width in windowWidth = width }
      }
      if store.fullscreen.isPresented {
        FullscreenPlayerContent(store: store, close: { store.fullscreen.close() }).ignoresSafeArea()
      }
      #if os(macOS)
      if let model = store.liveFullscreen.model {
        LiveFullscreenContent(model: model, canSend: store.account != nil) { store.liveFullscreen.close() }
          .ignoresSafeArea()
      }
      #endif
    }
    .overlay(alignment: .bottomTrailing) {
      ZStack(alignment: .bottomTrailing) {
        if showsNavigationMiniPlayer {
          MiniPlayer(store: store).padding(24).interfaceTransition(mini: true)
        }
      }.interfaceAnimation(showsNavigationMiniPlayer)
    }
    .overlay(alignment: .topLeading) {
      if !store.isAnyFullscreen && searchFocused && searchRequested && searchFieldFrame.width > 0 {
        SearchAssistance(store: store) { term in
          store.query = term
          dismissSearch()
          store.search()
        }
        .frame(width: searchFieldFrame.width).fixedSize(horizontal: false, vertical: true)
        .offset(x: searchFieldFrame.minX, y: searchFieldFrame.maxY + 6)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { searchPanelFrame = $0 }
      }
    }
    .ignoresSafeArea(.container, edges: .top)
    .environment(\.coverPreview, store.coverPreview)
    .onChange(of: store.showPlayer) { if store.showPlayer { store.coverPreview.stop() } }
    .onChange(of: store.navigationRevision) { store.coverPreview.stop() }
    .onChange(of: store.api.authenticationGeneration) { store.coverPreview.stop() }
    .onChange(of: phase) { if phase != .active { searchFocused = false; store.coverPreview.stop() } }
    .tint(biliPink).appAppearance().buttonStyle(.appGlassButton).menuStyle(MacControlMenuStyle())
    .frame(minWidth: 420, maxWidth: .infinity, minHeight: 560, maxHeight: .infinity)
    .background { InitialWindowFocus().frame(width: 0, height: 0) }
    .appWindowBackground()
  }
  private var presentedContent: some View {
    windowContent
    .background {
      MainWindowChrome(toolbarControls: [headerLeadingFrame, headerChannelsFrame, searchFieldFrame, headerRefreshFrame],
        searchRegions: [searchFieldFrame, searchPanelFrame], searchActive: searchFocused,
        dismissSearch: dismissSearch,
        windowInactive: { searchFocused = false; store.coverPreview.stop() }).frame(width: 0, height: 0)
    }
    .overlay {
      if let gallery = store.imageGallery {
        ZStack {
          Color.black.opacity(0.55)
            .ignoresSafeArea()
            .contentShape(Rectangle())
            .onTapGesture { store.imageGallery = nil }
          ImageGallery(target: gallery, onClose: { store.imageGallery = nil })
            .clipShape(.rect(cornerRadius: 20))
            .overlay {
              RoundedRectangle(cornerRadius: 20)
                .strokeBorder(.white.opacity(0.14), lineWidth: 1)
                .allowsHitTesting(false)
            }
            .shadow(color: .black.opacity(0.45), radius: 32, y: 12)
            .padding(28)
        }
        .transition(.opacity)
      }
    }
    .sheet(item: $diagnosticChallenge) { challenge in
      VStack {
        HStack { Text("官方验证").font(.headline); Spacer(); Button("关闭") { diagnosticChallenge = nil } }.padding(16)
        OfficialChallengeView(api: store.api, challenge: challenge) {
          diagnosticChallenge = nil
          let args = ProcessInfo.processInfo.arguments
          if let i = args.firstIndex(of: "--full-coin-check"), args.indices.contains(i + 2) {
            Task { await Diagnostics.fullCoinCheck(api: store.api, bvid: args[i + 1],
              output: URL(fileURLWithPath: args[i + 2]).appendingPathExtension("verified.json")) }
          }
        }
      }.frame(width: 640, height: 560)
    }
    .sheet(item: $store.reportTarget) { VideoReportForm(store: store, video: $0) }
    .confirmationDialog("拉黑这个 UP 主？", isPresented: Binding(get: { store.blockTarget != nil }, set: { if !$0 { store.blockTarget = nil } }), titleVisibility: .visible, presenting: store.blockTarget) { video in
      Button("拉黑", role: .destructive) { Task { await store.blockAuthor(video) }; store.blockTarget = nil }
    }
    .sheet(item: $store.webTarget) { target in
      VStack(spacing: 0) {
        HStack {
          Spacer()
          Button("完成") { store.webTarget = nil }
        }.padding(12)
        OfficialWebPanel(target: target, api: store.api)
      }.frame(minWidth: 1000, minHeight: 720)
    }
    .sheet(item: $store.profileTarget) { target in
      VStack {
        HStack {
          Spacer()
          Button("关闭") { store.profileTarget = nil }
        }.padding()
        ProfilePage(store: store, mid: target.id).padding(.horizontal, 16).padding(.bottom, 16)
      }.frame(minWidth: 900, minHeight: 650).background { GlassBackdrop() }
    }
    .overlay(alignment: .bottom) {
      if let text = store.interactionMessage {
        HStack {
          Text(text)
          Button {
            store.interactionMessage = nil
          } label: {
            Image(systemName: "xmark")
          }.buttonStyle(.pointerPlain)
        }.padding(14).appGlassEffect(.regular, in: .capsule).padding(20)
      }
    }
    .sheet(isPresented: $store.showLogin, onDismiss: { store.closeLogin() }) {
      LoginSheet(store: store)
    }
  }
  var body: some View {
    presentedContent
    .task {
      #if DEBUG
        if let url = LocalPlaybackFixture.url {
          LocalPlaybackFixture.prepare(store: store, url: url)
          return
        }
      #endif
      await runStartupTasks()
    }
    .task {
      let args = ProcessInfo.processInfo.arguments
      if let i = args.firstIndex(of: "--state-output"), args.indices.contains(i + 1) {
        await Diagnostics.state(store: store, output: URL(fileURLWithPath: args[i + 1]))
      }
    }
    .task(id: "\(phase):\(store.api.authenticationGeneration):\(store.account?.mid ?? 0)") {
      guard store.account != nil else { store.messageUnread.reset(); return }
      guard phase == .active else { return }
      await store.messageUnread.poll(api: store.api)
    }
    .onDisappear { handleDisappear() }
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
      store.playback.saveCurrentProgress()
    }
    .onChange(of: store.searchFocus) { searchRequested = true; searchFocused = true }
    .onChange(of: searchFocused) { if !searchFocused { searchRequested = false } }
    .onChange(of: store.query) { if searchFocused { searchRequested = true } }
    .onChange(of: store.showPlayer) { if store.showPlayer { dismissSearch() } }
    .onChange(of: store.playerFocus) { searchRequested = false; searchFocused = false; store.playback.focusPlayer() }
    .onChange(of: store.selectedFolder) { handleSelectedFolderChange() }
    .onChange(of: store.navigationRevision) {
      if !store.showPlayer && searchFocused { searchFocused = false }
    }
  }
  private func handleSelectedFolderChange() {
    guard store.destination == .favorites else { return }
    store.videos = []
    store.reload()
  }
  private func handleDisappear() {
    store.coverPreview.stop()
    store.playback.stop()
    store.danmaku.stop()
    store.comments.stop()
    #if DEBUG
      if LocalPlaybackFixture.url == nil { store.downloads.persist() }
    #else
      store.downloads.persist()
    #endif
  }
  private func runStartupTasks() async {
    await store.start()
    let args = ProcessInfo.processInfo.arguments
    if let i = args.firstIndex(of: "--full-coin-check"), args.indices.contains(i + 2) {
      await Diagnostics.fullCoinCheck(api: store.api, bvid: args[i + 1], output: URL(fileURLWithPath: args[i + 2]),
        showChallenge: args.contains("--show-coin-challenge") ? { diagnosticChallenge = $0 } : nil)
    }
    if let i = args.firstIndex(of: "--message-read-checks"), args.indices.contains(i + 1) { await Diagnostics.messageReadCheck(store: store, output: URL(fileURLWithPath: args[i + 1])) }
    if let i = args.firstIndex(of: "--feature-read-checks"), args.indices.contains(i + 1) { await Diagnostics.featureReadChecks(store: store, output: URL(fileURLWithPath: args[i + 1])) }
    if let i = args.firstIndex(of: "--preview-read-check"), args.indices.contains(i + 2) { await Diagnostics.previewReadCheck(api: store.api, bvid: args[i + 1], output: URL(fileURLWithPath: args[i + 2])) }
    if let i = args.firstIndex(of: "--special-diagnostics"), args.indices.contains(i + 2) {
      await Diagnostics.special(store: store, output: URL(fileURLWithPath: args[i + 1]), bvid: args[i + 2])
    }
    if let i = args.firstIndex(of: "--native-diagnostics"), args.indices.contains(i + 1) {
      await Diagnostics.nativeFeatures(store: store, output: URL(fileURLWithPath: args[i + 1]))
    }
    if let i = args.firstIndex(of: "--community-diagnostics"), args.indices.contains(i + 1) {
      await Diagnostics.community(store: store, output: URL(fileURLWithPath: args[i + 1]))
    }
    if let i = args.firstIndex(of: "--video-diagnostics"), args.indices.contains(i + 2) {
      await Diagnostics.run(
        store: store, output: URL(fileURLWithPath: args[i + 1]), bvids: [args[i + 2]])
    }
    if let i = args.firstIndex(of: "--diagnostics"), args.indices.contains(i + 1) {
      await Diagnostics.run(store: store, output: URL(fileURLWithPath: args[i + 1]))
    }
  }
  private func dismissSearch() {
    searchRequested = false
    searchFocused = false
    if store.query.isEmpty { compactSearchExpanded = false }
    NSApp.keyWindow?.makeFirstResponder(nil)
  }
  private var topbar: some View {
    HStack(spacing: 10) {
      HStack(spacing: 10) {
      if !isPortraitOrNarrow {
        Button { sidebarVisible.toggle() } label: {
          Image(systemName: "sidebar.left").font(.system(size: 16, weight: .medium))
        }.help(sidebarVisible ? (sidebarMode == .hidden ? "隐藏侧栏" : "收起侧栏文字") : "展开侧栏")
          .accessibilityLabel(sidebarVisible ? "收起侧栏" : "展开侧栏")
          .accessibilityIdentifier("toggle-sidebar")
      }
      if !effectiveShowsSidebar {
        MacNavigationMenu(store: store, preferences: navigation.preferences)
      }
      if store.showPlayer {
        Button {
          store.goBackFromVideo()
        } label: {
          Label("返回", systemImage: "chevron.left").font(.system(size: 15, weight: .medium))
        }.help(store.canReturnToVideo ? "返回上一个视频" : "返回列表")
          .accessibilityLabel(store.canReturnToVideo ? "返回上一个视频" : "返回列表")
        if store.canReturnToVideo {
          Button { store.leavePlayer() } label: {
            Image(systemName: "rectangle.grid.2x2").font(.system(size: 15, weight: .medium))
          }
            .help("直接返回列表").accessibilityLabel("直接返回列表")
        }
      }
      }.onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { headerLeadingFrame = $0 }
      if !store.showPlayer {
        MacTopChannelStrip(store: store, preferences: navigation.preferences)
          .frame(maxWidth: .infinity, alignment: .leading)
          .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { headerChannelsFrame = $0 }
      } else {
        Spacer(minLength: 0)
      }
      if shouldCollapseSearch {
        Button {
          compactSearchExpanded = true
          searchRequested = true
          searchFocused = true
        } label: {
          Image(systemName: "magnifyingglass").font(.system(size: 16, weight: .medium))
        }
        .help("搜索视频")
        .accessibilityLabel("搜索视频")
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { searchFieldFrame = $0 }
      } else {
        HStack(spacing: 8) {
          Image(systemName: "magnifyingglass").font(.system(size: 15)).foregroundStyle(.secondary)
          TextField("搜索视频或粘贴 BV 号", text: $store.query).font(.system(size: 15)).focused($searchFocused).textFieldStyle(.plain)
            .simultaneousGesture(TapGesture().onEnded { searchRequested = true })
            .onSubmit { dismissSearch(); store.search() }
            .onExitCommand { dismissSearch() }
          if !store.query.isEmpty {
            Button {
              store.clearSearch()
            } label: {
              Image(systemName: "xmark.circle.fill").font(.system(size: 16)).foregroundStyle(.secondary)
                .frame(width: 28, height: 28).contentShape(.rect)
            }.buttonStyle(.pointerPlain).help("清除搜索")
          } else if compactSearchExpanded {
            Button {
              dismissSearch()
            } label: {
              Image(systemName: "xmark").font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
                .frame(width: 26, height: 26).contentShape(.rect)
            }.buttonStyle(.pointerPlain).help("收起搜索")
          }
        }.padding(.horizontal, 14)
          .frame(maxWidth: store.showPlayer ? 520 : (windowWidth < 1180 ? 220 : 300))
          .frame(height: AppLayout.mainToolbarHeight)
          .background(.primary.opacity(0.065), in: .capsule)
          .overlay { Capsule().strokeBorder(.primary.opacity(0.09)).allowsHitTesting(false) }
          .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { searchFieldFrame = $0 }
      }
      if store.showPlayer {
        Spacer(minLength: 0)
      }
      Button {
        if store.showPlayer { store.playback.retry(api: store.api) } else { store.reload() }
      } label: {
        Image(systemName: "arrow.clockwise").font(.system(size: 16, weight: .medium))
      }.help("刷新")
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { headerRefreshFrame = $0 }
    }.toolbarButtons().padding(.horizontal, isPortraitOrNarrow ? 6 : 12).frame(height: AppLayout.mainToolbarHeight)
  }
  private var channelSwipeGesture: some Gesture {
    DragGesture(minimumDistance: 28, coordinateSpace: .local)
      .onEnded { value in
        guard !store.showPlayer, store.activeQuery.isEmpty else { return }
        let dx = value.translation.width
        let dy = value.translation.height
        guard abs(dx) >= 72, abs(dx) > abs(dy) * 1.8 else { return }
        let destinations = navigation.preferences.sidebarPages.compactMap { Destination(rawValue: $0.title) }
        guard let currentIndex = destinations.firstIndex(of: store.destination) else { return }
        let targetIndex = dx < 0 ? currentIndex + 1 : currentIndex - 1
        guard destinations.indices.contains(targetIndex) else { return }
        store.navigate(destinations[targetIndex])
      }
  }
  @ViewBuilder private var content: some View {
    ZStack {
      browsingContent.id(store.destination).clipShape(.rect(cornerRadius: AppLayout.panelRadius))
        .simultaneousGesture(channelSwipeGesture)
        .transition(.identity).interfacePageArrival(store.destination)
        .opacity(store.showPlayer ? 0 : 1)
        .allowsHitTesting(!store.showPlayer).accessibilityHidden(store.showPlayer)
        .zIndex(0)
      if store.showPlayer { PlayerPage(store: store).interfaceTransition().zIndex(1) }
    }
    .geometryGroup()
    .interfaceAnimation(store.showPlayer)
    .onChange(of: navigation.preferences) { normalizeDestination() }
  }
  private func normalizeDestination() {
    if [.messages, .history, .favorites, .later, .downloads, .profile, .web].contains(store.destination) { return }
    if let page = StartPage.allCases.first(where: { $0.title == store.destination.rawValue }),
       !navigation.preferences.allows(page) {
      store.navigate(Destination(rawValue: navigation.preferences.resolvedStart.title) ?? .profile)
    }
  }
  @ViewBuilder private var browsingContent: some View {
      switch store.destination {
      case .recommend, .popular, .regions, .favorites, .later: browse
      case .dynamic: NativeDynamicsPage(store: store)
      case .profile, .web:
        if let account = store.account { ProfilePage(store: store, mid: account.mid) }
        else { GuestAccountPage(store: store) }
      case .history: HistoryPage(store: store)
      case .downloads: DownloadPage(store: store)
      case .messages: NativeInboxPage(store: store)
      case .live: CatalogPage(store: store, kind: .live)
      case .bangumi: CatalogPage(store: store, kind: .bangumi)
      case .cinema: CatalogPage(store: store, kind: .cinema)
      }
  }
  private var browse: some View {
    ScrollViewReader { scrollProxy in
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 16) {
          Color.clear.frame(height: 0).id("browse-top")
          if browseScrollOffset < -16 || pullRefreshTriggered {
            HStack(spacing: 8) {
              if store.busy || pullRefreshTriggered {
                ProgressView().controlSize(.small)
                Text("正在刷新…")
              } else {
                Image(systemName: browseScrollOffset < -60 ? "arrow.up.circle.fill" : "arrow.down.circle")
                  .foregroundStyle(biliPink)
                Text(browseScrollOffset < -60 ? "松手立即刷新" : "继续下拉刷新")
              }
            }
            .font(.callout.weight(.medium))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
          }
          if !store.activeQuery.isEmpty || ![.recommend, .popular, .regions].contains(store.destination) {
            HStack(alignment: .firstTextBaseline) {
              Text(store.activeQuery.isEmpty ? store.destination.rawValue : "搜索结果").font(AppLayout.pageTitle)
              if !store.activeQuery.isEmpty { Text(store.activeQuery).foregroundStyle(.secondary) }
              Spacer()
              if store.busy { ProgressView().controlSize(.small) }
            }
          }
          if !store.activeQuery.isEmpty { SearchFilters(store: store) }
          if store.destination == .regions && store.activeQuery.isEmpty { RegionSelector(store: store) }
          if [.favorites, .later].contains(store.destination) && store.activeQuery.isEmpty { LibraryToolbar(store: store) }
          if store.destination == .favorites && !store.folders.isEmpty {
            Picker("收藏夹", selection: $store.selectedFolder) {
              ForEach(store.folders) { f in Text(f.title + "（\(f.count)）").tag(f.id) }
            }.pickerStyle(.menu)
          }
          if let error = store.error, store.videos.isEmpty { ErrorBanner(text: error) { store.reload() } }
          if store.videos.isEmpty && store.searchUsers.isEmpty && !store.busy && !store.restoring && store.error == nil {
            ContentUnavailableView(
              "没有找到视频", systemImage: "magnifyingglass", description: Text("换个关键词试试"))
          }
          if !store.activeQuery.isEmpty && store.searchOptions.users { SearchUserResults(store: store) } else {
            videoGrid(store.destination == .later && !store.libraryQuery.isEmpty ? store.videos.filter { $0.title.localizedCaseInsensitiveContains(store.libraryQuery) || $0.author.localizedCaseInsensitiveContains(store.libraryQuery) } : store.videos)
              .interfaceFade(store.videos.isEmpty)
          }
          if !store.videos.isEmpty || (!store.activeQuery.isEmpty && !store.searchUsers.isEmpty) {
            LoadMoreFooter(loading: store.busy, hasMore: store.hasMore, error: store.error, count: store.videos.count + store.searchUsers.count) { store.more() }
          }
        }.padding(AppLayout.pageInset).padding(.vertical, 8)
      }
      .onScrollGeometryChange(for: CGFloat.self) { geometry in
        geometry.contentOffset.y + geometry.contentInsets.top
      } action: { _, offset in
        browseScrollOffset = offset
        if offset < -64, !store.busy, !pullRefreshTriggered {
          pullRefreshTriggered = true
          store.reload()
        } else if offset >= -12, pullRefreshTriggered, !store.busy {
          pullRefreshTriggered = false
        }
      }
      .onChange(of: store.busy) { _, busy in
        if !busy && browseScrollOffset >= -12 { pullRefreshTriggered = false }
      }
      .onChange(of: store.scrollToTopTrigger) {
        withAnimation(.easeInOut(duration: 0.25)) {
          scrollProxy.scrollTo("browse-top", anchor: .top)
        }
      }
      .modifier(RememberedScroll(memory: store.browsePosition, tracking: !store.showPlayer && !store.busy,
        scrollingChanged: { store.coverPreview.setScrolling($0) }))
      .onDisappear { store.coverPreview.stop(); store.coverPreview.setScrolling(false) }
      .id(store.browseKey)
      .accessibilityIdentifier("browse-list")
      .overlay { if store.busy && store.videos.isEmpty { ProgressView("正在加载") } }
      .overlay(alignment: .bottomTrailing) {
        if browseScrollOffset > 520 && !store.showPlayer {
          Button {
            withAnimation(.easeInOut(duration: 0.25)) {
              scrollProxy.scrollTo("browse-top", anchor: .top)
            }
          } label: {
            Image(systemName: "arrow.up")
              .font(.system(size: 16, weight: .semibold))
              .frame(width: 44, height: 44)
          }
          .buttonStyle(.plain)
          .foregroundStyle(.primary)
          .appGlassEffect(.regular, in: .circle)
          .shadow(color: .black.opacity(0.25), radius: 10, y: 4)
          .padding(.trailing, 20)
          .padding(.bottom, showsNavigationMiniPlayer ? 170 : 22)
          .help("回到顶部")
          .accessibilityLabel("回到顶部")
          .transition(.opacity.combined(with: .scale(scale: 0.85)))
        }
      }
    }
  }
  @ViewBuilder private func videoCardMenuItems(for video: Video) -> some View {
    Button("播放") { store.open(video.bvid) }
    Button("稍后再看") { Task { do { let aid = try await store.api.videoAid(video); await store.addLater(aid) } catch { store.interactionMessage = error.localizedDescription } } }
    if store.destination == .later { Button("从稍后再看移除") { Task { do { try await store.api.removeWatchLater(video); store.reload() } catch { store.interactionMessage = error.localizedDescription } } } }
    Button("复制链接") {
      NSPasteboard.general.clearContents()
      NSPasteboard.general.setString(
        "https://www.bilibili.com/video/\(video.bvid)", forType: .string)
    }
    Link("在浏览器打开", destination: URL(string: "https://www.bilibili.com/video/\(video.bvid)")!)
    VideoContextActions(store: store, video: video)
  }
  private func videoGrid(_ videos: [Video]) -> some View {
    let shown = !blockedKeywords.isEmpty && store.activeQuery.isEmpty && store.destination == .recommend
      ? videos.excludingRecommendationKeywords(blockedKeywords) : videos
    let blocked = store.blockedAuthors
    let filtered = blocked.isEmpty ? shown : shown.filter { !blocked.contains($0.ownerID ?? 0) }
    let contentWidth = max(320, windowWidth - visibleSidebarWidth - 48)
    let gap: CGFloat = contentWidth < 760 ? 12 : homeCardDensity.gridSpacing
    let columns: [GridItem] = contentWidth < 760
      ? [GridItem(.flexible(), spacing: gap), GridItem(.flexible(), spacing: gap)]
      : [GridItem(.adaptive(minimum: homeCardDensity.minColumnWidth, maximum: homeCardDensity.maxColumnWidth), spacing: gap)]
    return LazyVGrid(
      columns: columns,
      alignment: .leading, spacing: gap
    ) {
      ForEach(filtered) { video in
        ZStack(alignment: .bottomTrailing) {
          Button {
            store.openFeedVideo(video)
          } label: {
            VideoCard(
              video: video,
              titleFontSize: contentWidth < 760 ? 14 : homeCardDensity.titleFontSize,
              metaFontSize: contentWidth < 760 ? 12 : homeCardDensity.metaFontSize,
              reservesMenuSpace: true
            ).equatable()
          }.buttonStyle(InterfacePressStyle())
            .accessibilityIdentifier("video-card-" + video.bvid)
            .contextMenu { videoCardMenuItems(for: video) }
          Menu {
            videoCardMenuItems(for: video)
          } label: {
            Image(systemName: "ellipsis")
              .font(.system(size: 13, weight: .semibold))
              .foregroundStyle(.secondary)
              .frame(width: 28, height: 24)
              .contentShape(.rect)
          }
          .menuStyle(.borderlessButton)
          .menuIndicator(.hidden)
          .fixedSize()
          .padding(.trailing, 8)
          .padding(.bottom, 6)
          .help("更多操作")
          .accessibilityLabel("更多操作")
        }
      }
    }
  }
}
struct VideoCard: View, Equatable {
  let video: Video
  var showsViews = true
  var titleFontSize: CGFloat = 15
  var metaFontSize: CGFloat = 12.5
  var reservesMenuSpace = false
  @Environment(\.coverPreview) private var preview
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
    lhs.video == rhs.video && lhs.showsViews == rhs.showsViews
      && lhs.titleFontSize == rhs.titleFontSize && lhs.metaFontSize == rhs.metaFontSize
      && lhs.reservesMenuSpace == rhs.reservesMenuSpace
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Thumbnail(url: video.cover, mode: .fill).aspectRatio(16 / 9, contentMode: .fit)
      .overlay(alignment: .bottom) {
        HStack(spacing: 8) {
          if showsViews {
            Label(video.views.formatted(.number.notation(.compactName).locale(Locale(identifier: "zh_CN"))), systemImage: "play.fill")
              .accessibilityLabel("播放量 \(video.views)")
          }
          Spacer(minLength: 4)
          Text(duration(video.duration)).monospacedDigit()
        }.font(.caption.weight(.medium)).foregroundStyle(.white).padding(8)
          .background(alignment: .bottom) {
            LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .top, endPoint: .bottom)
              .padding(.top, -12)
          }
      }.overlay {
        if let preview, preview.activeID == video.bvid {
          CoverPreviewOverlay(preview: preview, token: preview.identity).id(preview.identity)
        }
      }.clipShape(.rect(cornerRadius: AppLayout.mediaRadius))
        .onHover { inside in
          if inside && !reduceMotion { preview?.hover(video) }
          else { preview?.stop(videoID: video.bvid) }
        }
        .onDisappear { preview?.stop(videoID: video.bvid) }
      Text(video.title).font(.system(size: titleFontSize, weight: .medium)).lineLimit(2, reservesSpace: true)
        .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(.primary).help(video.title)
      HStack(spacing: 8) {
        Text(video.author).lineLimit(1).truncationMode(.tail)
        Spacer(minLength: 2)
        if let date = video.publishedAt {
          Text(date, format: .dateTime.year().month(.twoDigits).day(.twoDigits))
            .fixedSize().help("发布时间 · " + date.formatted(AppDateFormat.timestamp))
        }
      }.font(.system(size: metaFontSize)).foregroundStyle(.secondary)
        .padding(.trailing, reservesMenuSpace ? 28 : 0)
    }.padding(8).padding(.bottom, 2)
      .background(.primary.opacity(0.045), in: .rect(cornerRadius: AppLayout.panelRadius))
      .contentShape(.rect(cornerRadius: AppLayout.panelRadius))
  }
  private func duration(_ t: Int) -> String {
    t >= 3600
      ? String(format: "%d:%02d:%02d", t / 3600, t / 60 % 60, t % 60)
      : String(format: "%d:%02d", t / 60, t % 60)
  }
}
struct Thumbnail: View {
  let url: String
  let mode: ContentMode
  var placeholder = "play.rectangle"
  @State private var loaded: (url: String, pixels: Int, image: CGImage)?
  @Environment(\.displayScale) private var displayScale
  var body: some View {
    GeometryReader { g in
      let pixels = ThumbnailCache.displayPixels(g.size, scale: displayScale)
      Group {
        if let loaded, loaded.url == url {
          Image(decorative: loaded.image, scale: 1).resizable().aspectRatio(contentMode: mode)
        } else {
          Rectangle().fill(.quaternary).overlay {
            Image(systemName: placeholder).font(.title).foregroundStyle(.tertiary)
          }
        }
      }.frame(width: g.size.width, height: g.size.height).clipped().contentShape(.rect)
      .task(id: "\(url)|\(pixels)") {
        guard pixels > 0 else { return }
        if let loaded, loaded.url == url, loaded.pixels >= pixels { return }
        guard let target = BiliImageURL.parse(url),
          let decoded = try? await ThumbnailCache.shared.thumbnail(target, maxPixelSize: pixels), !Task.isCancelled
        else { return }
        loaded = (url, pixels, decoded)
      }
    }.onDisappear { loaded = nil }
  }
}
struct ErrorBanner: View {
  let text: String
  let retry: () -> Void
  var body: some View {
    HStack {
      Image(systemName: "exclamationmark.circle")
      Text(text).textSelection(.enabled)
      Spacer()
      Button("重试", action: retry)
    }.padding(16).floatingGlass(AppLayout.panelRadius)
  }
}
struct PlayerPage: View {
  @Bindable var store: Store
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @AppStorage("interfaceAnimations") private var interfaceAnimations = true
  @State private var scrollPosition = ScrollPosition(edge: .top)
  @State private var videoAboveViewport = false
  @State private var dismissedScrollMiniPlayer = false
  @State private var offlineDanmakuManager = false
  @State private var displayedVideoWidth: CGFloat = 0
  @State private var videoBottom: CGFloat = 0
  private let contentCoordinates = "mac-player-scroll-content"
  @AppStorage("showScrollMiniPlayer") private var scrollMiniPlayer = true
  @AppStorage("widePlaybackViewport") private var widePlaybackViewport = false
  @AppStorage("showRelatedVideos") private var showRelatedVideos = true

  private var usesScrollMiniPlayer: Bool {
    scrollMiniPlayer && store.playback.detail != nil && videoAboveViewport && !store.playback.pictureInPicture.isPresented
  }

  private var showsScrollMiniPlayer: Bool {
    store.isPlaybackOpen && usesScrollMiniPlayer && !dismissedScrollMiniPlayer && !store.isAnyFullscreen
  }

  var body: some View {
    let p = store.playback
    GeometryReader { viewport in
      let availableWidth = max(0, viewport.size.width - AppMetrics.pageInset * 2)
      let hasRecommendations = showRelatedVideos && (p.isOffline ? !store.extras.related.isEmpty
        : store.extras.hasRecommendationSection(for: p.detail?.video.bvid))
      let sidebar = hasRecommendations && !widePlaybackViewport && availableWidth >= 980
      let sidebarWidth = min(304, max(246, availableWidth * 0.25))
      ScrollView {
        SidePanelLayout(panelWidth: sidebar ? sidebarWidth : 0, spacing: 18, edge: .trailing) {
          playerColumn(viewportHeight: viewport.size.height - AppMetrics.pageInset * 2,
            showsInlineRecommendations: hasRecommendations && !sidebar)
            .frame(maxWidth: .infinity, alignment: .leading)
          ZStack(alignment: .topLeading) {
            if sidebar {
              RelatedVideos(store: store, inSidebar: true).id(p.detail?.video.bvid)
                .frame(width: sidebarWidth, alignment: .topLeading).transition(.opacity)
            }
          }.frame(maxWidth: .infinity, alignment: .leading).clipped()
        }.interfaceAnimation(sidebar, animation: .easeInOut(duration: 0.28)).padding(AppMetrics.pageInset)
          .coordinateSpace(name: contentCoordinates)
      }.scrollPosition($scrollPosition)
        .onScrollGeometryChange(for: Bool.self) { geometry in
          videoBottom > 0 && geometry.visibleRect.minY >= videoBottom
        } action: { _, aboveViewport in
          videoAboveViewport = aboveViewport
          if !aboveViewport { dismissedScrollMiniPlayer = false }
        }
        .clipShape(.rect(cornerRadius: AppLayout.panelRadius))
        .background(.primary.opacity(0.035), in: .rect(cornerRadius: AppLayout.panelRadius))
        .overlay(alignment: .bottomTrailing) {
          ZStack(alignment: .bottomTrailing) {
            if showsScrollMiniPlayer {
              MiniPlayer(store: store, onReturn: {
                withAnimation(interfaceAnimations && !reduceMotion ? .easeInOut(duration: 0.25) : nil) {
                  scrollPosition.scrollTo(edge: .top)
                }
              }, onClose: {
                dismissedScrollMiniPlayer = true
                p.pausePlayback()
              }, returnLabel: "回到视频").padding(12).interfaceTransition(mini: true)
            }
          }.interfaceAnimation(showsScrollMiniPlayer)
        }
    }
    .onChange(of: store.playerFocus) { resetScroll() }
    .onChange(of: p.requestedBVID) { resetScroll() }
    .sheet(isPresented: $offlineDanmakuManager) { DanmakuManagement(store: store) }
    .task(id: p.selectedCID) {
      #if DEBUG
      if LocalPlaybackFixture.url != nil {
        store.danmaku.items = LocalPlaybackFixture.danmaku
        return
      }
      #endif
      if p.isOffline {
        store.danmaku.start(cid: p.selectedCID, api: store.api, player: p.player, localSidecar: p.localDanmaku)
      } else if let detail = p.detail, p.selectedCID > 0 {
        store.danmaku.start(cid: p.selectedCID, aid: detail.aid, api: store.api, player: p.player)
        await store.extras.loadPlayback(detail: detail, cid: p.selectedCID, api: store.api)
      }
    }
    .task(id: "\(p.detail?.video.bvid ?? ""):\(showRelatedVideos)") {
      if let detail = p.detail, !p.isOffline {
        await store.extras.loadDiscovery(detail: detail, api: store.api, includeRelated: showRelatedVideos)
      }
    }
  }

  private func resetScroll() {
    dismissedScrollMiniPlayer = false
    videoAboveViewport = false
    scrollPosition.scrollTo(edge: .top)
  }

  private func playerColumn(viewportHeight: CGFloat, showsInlineRecommendations: Bool) -> some View {
    let p = store.playback
    let compactPlaybackControls = displayedVideoWidth < 670
    return LazyVStack(alignment: .leading, spacing: AppMetrics.sectionSpacing) {
        PlaybackViewportLayout(viewportHeight: viewportHeight, fillsWidth: widePlaybackViewport) {
          Group {
            if let detail = p.detail { header(detail) }
            else { Color.clear.frame(height: 44) }
          }
          InlinePlaybackSurface(store: store, isInlineVisible: !usesScrollMiniPlayer,
            controlsScrollMiniPlayer: showsScrollMiniPlayer, usesCompactControls: compactPlaybackControls)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { displayedVideoWidth = $0 }
            .onGeometryChange(for: CGFloat.self) { proxy in
              proxy.frame(in: .named(contentCoordinates)).maxY
            } action: { videoBottom = $0 }
          VStack(alignment: .leading, spacing: 14) {
            if let detail = p.detail, detail.aid > 0 { DanmakuComposer(store: store, aid: detail.aid) }
            if let error = p.error {
              ErrorBanner(text: error) { p.retry(api: store.api) }
            }
            informationToolbar(showsWatchLater: !compactPlaybackControls)
            if let d = p.detail {
              if d.aid > 0 {
                VideoActionBar(store: store, detail: d, showsPlaybackOptions: compactPlaybackControls)
              } else if compactPlaybackControls {
                HStack {
                  Spacer(minLength: 0)
                  PlaybackOptionsControls(store: store, onShowDanmakuList: { offlineDanmakuManager = true })
                }
              }
            }
          }
        }.interfaceAnimation(widePlaybackViewport, animation: .easeInOut(duration: 0.28))
        if let d = p.detail {
          if !d.description.isEmpty {
            Text(d.description).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
              .lineSpacing(5).padding(.top, 4)
          }
          VideoDiscovery(store: store)
          if showsInlineRecommendations { RelatedVideos(store: store, inSidebar: false) }
          if d.aid > 0 {
            Divider().padding(.vertical, 4)
            CommentsView(store: store, aid: d.aid, loadsWhenVisible: true).id(d.aid).padding(.top, 4)
          }
        }
    }
  }
  @ViewBuilder private func informationToolbar(showsWatchLater: Bool) -> some View {
    if let detail = store.playback.detail {
      ViewThatFits(in: .horizontal) {
        HStack(spacing: 12) {
          metadata(detail.video)
          Spacer(minLength: 8)
          secondaryPlaybackActions(showsWatchLater: showsWatchLater).labelStyle(.titleAndIcon).fixedSize()
        }
        HStack(spacing: 12) {
          metadata(detail.video)
          Spacer(minLength: 8)
          secondaryPlaybackActions(showsWatchLater: showsWatchLater).labelStyle(.iconOnly).fixedSize()
        }
        VStack(alignment: .leading, spacing: 8) {
          metadata(detail.video)
          secondaryPlaybackActions(showsWatchLater: showsWatchLater).labelStyle(.iconOnly)
        }
      }
    } else {
      HStack {
        secondaryPlaybackActions(showsWatchLater: showsWatchLater)
        Spacer(minLength: 0)
      }
    }
  }

  private func secondaryPlaybackActions(showsWatchLater: Bool) -> some View {
    HStack(spacing: 6) {
      Button {
        widePlaybackViewport.toggle()
      } label: {
        Label(widePlaybackViewport ? "适应窗口" : "宽屏播放", systemImage: widePlaybackViewport ? "rectangle.compress.vertical" : "rectangle.expand.vertical")
      }.help(widePlaybackViewport ? "画面和操作区适应窗口" : "放大视频至内容区全宽，向下滚动查看操作区")
        .accessibilityIdentifier("player-wide-viewport")
      if showsWatchLater, let detail = store.playback.detail, detail.aid > 0 {
        WatchLaterButton(store: store, aid: detail.aid)
      }
      PlaybackFeatureControls(store: store)
      downloadMenu
    }.toolbarButtons()
  }

  @ViewBuilder private var downloadMenu: some View {
    let p = store.playback
    if let d = p.detail, p.streams != nil {
      Menu {
        Button("缓存到应用") {
          store.downloads.enqueue(
            video: d.video, cid: p.selectedCID, qn: p.selectedQuality, api: store.api,
            cached: true)
        }
        Button("下载到其他位置…") {
          store.downloads.enqueue(
            video: d.video, cid: p.selectedCID, qn: p.selectedQuality, api: store.api,
            cached: false)
        }
        Divider()
        Button("下载弹幕 XML…") {
          Task {
            await store.downloads.saveDanmaku(
              video: d.video, cid: p.selectedCID, api: store.api)
          }
        }
      } label: {
        Label("下载", systemImage: "arrow.down").foregroundStyle(.primary)
      }.tint(.primary).disabled(p.loading).help("下载")
    }
  }

  private func header(_ detail: Detail) -> some View {
    VStack(alignment: .leading, spacing: 5) {
      Text(detail.video.title).font(.title2.weight(.semibold))
        .fixedSize(horizontal: false, vertical: true)
        .textSelection(.enabled).accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("player-video-title")
      author(detail).font(.caption).foregroundStyle(.secondary)
    }.frame(maxWidth: .infinity, alignment: .leading)
  }
  private func author(_ detail: Detail) -> some View {
    Button { store.showProfile(detail.ownerID) } label: {
      Text(detail.video.author).lineLimit(1).truncationMode(.middle).help(detail.video.author)
    }.buttonStyle(.pointerPlain).disabled(detail.ownerID <= 0)
  }
  private func metadata(_ video: Video) -> some View {
    HStack(spacing: 12) {
      Label("\(video.views.formatted()) 次播放", systemImage: "play")
      if let date = video.publishedAt {
        Text(date, format: .dateTime.year().month(.twoDigits).day(.twoDigits))
          .help("发布时间 · " + date.formatted(AppDateFormat.timestamp))
          .accessibilityLabel("发布于 " + date.formatted(AppDateFormat.timestamp))
      }
      Text(video.bvid).textSelection(.enabled)
    }.font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: true, vertical: false)
  }
}
#if DEBUG
/// Explicit local-only preview: no login restoration, remote metadata or history writes.
@MainActor private enum LocalPlaybackFixture {
  static var url: URL? {
    let arguments = ProcessInfo.processInfo.arguments
    if let index = arguments.firstIndex(of: "--local-playback-fixture"),
      arguments.indices.contains(index + 1) {
      return URL(fileURLWithPath: arguments[index + 1])
    }
    guard let bundleID = Bundle.main.bundleIdentifier, bundleID.hasSuffix(".FeedbackQA"),
      let path = UserDefaults.standard.string(forKey: "qaLocalPlaybackFixture") else { return nil }
    return URL(fileURLWithPath: path)
  }
  static func prepare(store: Store, url: URL) {
    store.playback.onProgress = nil
    store.playback.onEnded = nil
    store.history = []
    store.restoring = false
    store.busy = false
    store.hasMore = false
    store.destination = .recommend
    let video = Video(bvid: "LOCAL-PREVIEW", title: "本地播放与界面检查 · 长标题、发布日期及播放信息", cover: "",
      author: "本地测试素材", duration: 90, views: 123456, publishedAt: Date(timeIntervalSince1970: 1793491200))
    store.playback.openLocal(url, video: video)
    if Bundle.main.bundleIdentifier?.hasSuffix(".FeedbackQA") == true,
      UserDefaults.standard.bool(forKey: "qaRelatedVideos") {
      store.extras.related = (1...12).map { index in
        Video(bvid: "QA-\(index)", title: "推荐视频 \(index) · 横向封面与两行标题检查", cover: "",
          author: "本地测试素材", duration: index * 71, views: index * 1148)
      }
    }
    store.isPlaybackOpen = true
    store.showPlayer = true
    store.playerFocus += 1
  }
  static var danmaku: [Danmaku] {
    (0..<180).map { (index: Int) -> Danmaku in
      let mode: Int = index % 19 == 0 ? 5 : (index % 23 == 0 ? 4 : 1)
      let color: Int = index % 5 == 0 ? 0x66DDFF : 0xFFFFFF
      let text: String = index.isMultiple(of: 3) ? "本地滚动弹幕 · 暂停、全屏与字号检查 \(index)" : "中文弹幕清晰度 \(index)"
      return Danmaku(id: "local-preview-\(index)", time: Double(index) * 0.5,
        mode: mode, size: 25, color: color, text: text)
    }
  }
}
#endif
struct LoginSheet: View {
  @Bindable var store: Store
  var body: some View {
    VStack(spacing: 20) {
      HStack {
        Text("登录哔哩哔哩").font(.title2.weight(.semibold))
        Spacer()
        Button {
          store.showLogin = false
        } label: {
          Image(systemName: "xmark")
        }.buttonStyle(.pointerGlass).help("关闭")
      }
      ZStack {
        RoundedRectangle(cornerRadius: 16).fill(.white)
        if let image = store.qrImage {
          Image(nsImage: image).interpolation(.none).resizable().scaledToFit().padding(16).opacity(
            store.loginExpired ? 0.15 : 1)
        }
        if store.qrImage == nil && !store.loginExpired { ProgressView() }
        if store.loginExpired { Button("刷新二维码") { store.refreshQR() }.buttonStyle(.pointerGlassProminent) }
      }.frame(width: 230, height: 230)
      Text(store.loginStatus).font(.callout).foregroundStyle(.secondary)
      Text("一次扫码即可使用浏览、收藏与投币。登录不会自动投币。")
        .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
      Text("登录信息保存在 macOS 钥匙串").font(.caption).foregroundStyle(.tertiary)
    }.padding(28).frame(width: 380).background { GlassBackdrop() }
  }
}
