import CarPlay
import Combine
import MusicKit
import SwiftData
import UIKit

@objc(CarPlaySceneDelegate)
@MainActor
final class CarPlaySceneDelegate: UIResponder,
    CPTemplateApplicationSceneDelegate,
    CPNowPlayingTemplateObserver
{
    private var interfaceController: CPInterfaceController?
    private var cancellables = Set<AnyCancellable>()
    private var reloadTask: Task<Void, Never>?

    private let libraryTemplate = CPListTemplate(title: "Library", sections: [])
    private let queueTemplate = CPListTemplate(title: "Up Next", sections: [])

    private var playback: PlaybackService { PlaybackService.shared }
    private var context: ModelContext { AppContainer.shared.mainContext }

    private var itemLimit: Int { CPListTemplate.maximumItemCount }

    override init() {
        super.init()
        print("[CarPlay] delegate init")
    }

    // MARK: - Scene lifecycle

    @objc func templateApplicationScene(
        _ templateApplicationScene: CPTemplateApplicationScene,
        didConnect interfaceController: CPInterfaceController
    ) {
        print("[CarPlay] connected")
        self.interfaceController = interfaceController

        configureTabs()
        configureNowPlaying()
        reloadBrowse()
        reloadQueue()
        bindUpdates()
        preloadLibrary()

        let tabBar = CPTabBarTemplate(
            templates: [libraryTemplate, queueTemplate]
        )

        interfaceController.setRootTemplate(
            tabBar,
            animated: false,
            completion: nil
        )
    }

    @objc func templateApplicationScene(
        _ templateApplicationScene: CPTemplateApplicationScene,
        didDisconnectInterfaceController interfaceController: CPInterfaceController
    ) {
        print("[CarPlay] disconnected")
        CPNowPlayingTemplate.shared.remove(self)
        cancellables.removeAll()
        reloadTask?.cancel()
        self.interfaceController = nil
    }

    // MARK: - Setup

    private func configureTabs() {
        libraryTemplate.tabTitle = "Library"
        libraryTemplate.tabImage = UIImage(systemName: "music.note.list")
        libraryTemplate.emptyViewTitleVariants = ["No playlists yet"]

        queueTemplate.tabTitle = "Up Next"
        queueTemplate.tabImage = UIImage(systemName: "list.bullet")
        queueTemplate.emptyViewTitleVariants = ["Nothing is playing"]
    }

    private func configureNowPlaying() {
        let nowPlaying = CPNowPlayingTemplate.shared
        nowPlaying.add(self)
        nowPlaying.isUpNextButtonEnabled = true
        nowPlaying.upNextTitle = "Queue"
        updateNowPlayingButtons(artistOnly: playback.isArtistOnlyOn)
    }

    private func updateNowPlayingButtons(artistOnly: Bool) {
        let icon = UIImage(systemName: artistOnly ? "person.fill" : "person")
            ?? UIImage()

        let artistButton = CPNowPlayingImageButton(image: icon) { _ in
            Task { @MainActor in
                await PlaybackService.shared.toggleArtistOnly()
            }
        }

        let shuffleButton = CPNowPlayingShuffleButton { _ in
            Task { @MainActor in
                PlaybackService.shared.toggleShuffle()
            }
        }

        let repeatButton = CPNowPlayingRepeatButton { _ in
            Task { @MainActor in
                PlaybackService.shared.cycleRepeat()
            }
        }

        CPNowPlayingTemplate.shared.updateNowPlayingButtons(
            [shuffleButton, repeatButton, artistButton]
        )
    }

    private func bindUpdates() {
        cancellables.removeAll()

        playback.$isArtistOnlyOn
            .dropFirst()
            .sink { [weak self] isOn in
                self?.updateNowPlayingButtons(artistOnly: isOn)
            }
            .store(in: &cancellables)

        playback.player.queue.objectWillChange
            .debounce(for: .milliseconds(600), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.reloadQueue()
            }
            .store(in: &cancellables)

        NotificationCenter.default
            .publisher(for: ModelContext.didSave)
            .debounce(for: .milliseconds(600), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.reloadBrowse()
            }
            .store(in: &cancellables)
    }

    private func preloadLibrary() {
        Task { @MainActor in
            let descriptor = FetchDescriptor<PlaylistNode>(
                predicate: #Predicate { $0.appleMusicPlaylistID != nil }
            )

            let ids = Set(
                ((try? context.fetch(descriptor)) ?? [])
                    .compactMap { $0.appleMusicPlaylistID }
            )

            for id in ids {
                await ArtworkCache.shared.warm(playlistID: id)
            }

            reloadBrowse()
        }
    }

    // MARK: - Now Playing observer

    @objc func nowPlayingTemplateUpNextButtonTapped(
        _ nowPlayingTemplate: CPNowPlayingTemplate
    ) {
        let list = CPListTemplate(
            title: "Up Next",
            sections: queueSections()
        )

        interfaceController?.pushTemplate(list, animated: true, completion: nil)
    }

    // MARK: - Data

    private func fetchRoots() -> [PlaylistNode] {
        let descriptor = FetchDescriptor<PlaylistNode>(
            predicate: #Predicate { $0.parent == nil },
            sortBy: [SortDescriptor(\.sortIndex)]
        )

        return (try? context.fetch(descriptor)) ?? []
    }

    private func fetchPinned() -> [PlaylistNode] {
        let descriptor = FetchDescriptor<PlaylistNode>(
            predicate: #Predicate { $0.pinnedAt != nil }
        )

        return ((try? context.fetch(descriptor)) ?? []).sorted {
            ($0.pinnedAt ?? .distantPast) < ($1.pinnedAt ?? .distantPast)
        }
    }

    // MARK: - Library tab

    private func reloadBrowse() {
        var sections: [CPListSection] = []
        
        let recent = recentTracks(limit: CPMaximumNumberOfGridImages)

        if !recent.isEmpty {
            sections.append(
                CPListSection(
                    items: [recentRow(recent)],
                    header: "Recently Played",
                    sectionIndexTitle: nil
                )
            )
        }

        let pinned = fetchPinned()
        let roots = fetchRoots()

        if !pinned.isEmpty {
            sections.append(
                CPListSection(
                    items: [imageRow(nodes: pinned)],
                    header: "Pinned",
                    sectionIndexTitle: nil
                )
            )
        }

        if !roots.isEmpty {
            sections.append(
                CPListSection(
                    items: [imageRow(nodes: roots)],
                    header: "Playlists",
                    sectionIndexTitle: nil
                )
            )
        }

        if roots.count > CPMaximumNumberOfGridImages {
            sections.append(CPListSection(items: [allPlaylistsItem(roots)]))
        }

        libraryTemplate.updateSections(sections)
    }

    private func scheduleBrowseReload() {
        reloadTask?.cancel()

        reloadTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            self?.reloadBrowse()
        }
    }

    private func imageRow(nodes: [PlaylistNode]) -> CPListImageRowItem {
        let limited = Array(nodes.prefix(CPMaximumNumberOfGridImages))

        let row = CPListImageRowItem(
            text: nil,
            elements: limited.map { element(for: $0) },
            allowsMultipleLines: true
        )

        row.listImageRowHandler = { [weak self] _, index, completion in
            Task { @MainActor in
                if let self, index < limited.count {
                    self.open(limited[index])
                }
                completion()
            }
        }

        return row
    }

    private func element(for node: PlaylistNode) -> CPListImageRowItemRowElement {
        let isFolder = !node.children.isEmpty

        let subtitle = isFolder
            ? "\(node.children.count) playlists"
            : "\(node.tracks.count) songs"

        let artwork = representativeArtwork(for: node)
        let cached = artwork.flatMap {
            CarPlayArtworkLoader.shared.cachedImage(for: $0)
        }

        let image = cached
            ?? placeholder(symbol: isFolder ? "folder.fill" : "music.note.list")

        if let artwork, cached == nil {
            Task { @MainActor in
                if await CarPlayArtworkLoader.shared.image(for: artwork) != nil {
                    scheduleBrowseReload()
                }
            }
        }

        return CPListImageRowItemRowElement(
            image: image,
            title: node.name,
            subtitle: subtitle
        )
    }

    private func placeholder(symbol: String) -> UIImage {
        let size = CPListImageRowItemElement.maximumImageSize

        return UIGraphicsImageRenderer(size: size).image { context in
            UIColor.darkGray.setFill()
            context.fill(CGRect(origin: .zero, size: size))

            let config = UIImage.SymbolConfiguration(pointSize: size.width * 0.4)

            if let icon = UIImage(systemName: symbol, withConfiguration: config)?
                .withTintColor(.white, renderingMode: .alwaysOriginal)
            {
                icon.draw(
                    at: CGPoint(
                        x: (size.width - icon.size.width) / 2,
                        y: (size.height - icon.size.height) / 2
                    )
                )
            }
        }
    }

    private func allPlaylistsItem(_ roots: [PlaylistNode]) -> CPListItem {
        let item = CPListItem(
            text: "All playlists",
            detailText: "\(roots.count) playlists",
            image: UIImage(systemName: "list.bullet")
        )

        item.accessoryType = .disclosureIndicator

        item.handler = { [weak self] _, completion in
            Task { @MainActor in
                if let self {
                    let items = roots
                        .prefix(self.itemLimit)
                        .map { self.nodeItem(for: $0) }

                    let list = CPListTemplate(
                        title: "Playlists",
                        sections: [CPListSection(items: Array(items))]
                    )

                    self.interfaceController?.pushTemplate(
                        list,
                        animated: true,
                        completion: nil
                    )
                }
                completion()
            }
        }

        return item
    }

    private func open(_ node: PlaylistNode) {
        interfaceController?.pushTemplate(
            nodeTemplate(for: node),
            animated: true,
            completion: nil
        )
    }

    private func nodeItem(for node: PlaylistNode) -> CPListItem {
        let isFolder = !node.children.isEmpty

        let detail = isFolder
            ? "\(node.children.count) playlists"
            : "\(node.tracks.count) songs"

        let item = CPListItem(
            text: node.name,
            detailText: detail,
            image: UIImage(systemName: isFolder ? "folder.fill" : "music.note.list")
        )

        item.accessoryType = .disclosureIndicator

        item.handler = { [weak self] _, completion in
            Task { @MainActor in
                self?.open(node)
                completion()
            }
        }

        applyArtwork(representativeArtwork(for: node), to: item)

        return item
    }

    // MARK: - Playlist screen

    private func nodeTemplate(for node: PlaylistNode) -> CPListTemplate {
        let play = actionItem(title: "Play", symbol: "play.fill") { [weak self] in
            await self?.start(node, shuffled: false)
        }

        let shuffle = actionItem(title: "Shuffle", symbol: "shuffle") { [weak self] in
            await self?.start(node, shuffled: true)
        }

        let children = node.pinnedChildren + node.unpinnedChildren

        let songs = node.sortedTracks
            .prefix(max(itemLimit - 3, 0))
            .map { trackItem($0, in: node) }

        var sections = [CPListSection(items: [play, shuffle])]

        if !children.isEmpty {
            sections.append(
                CPListSection(
                    items: [imageRow(nodes: children)],
                    header: "Playlists",
                    sectionIndexTitle: nil
                )
            )
        }

        if !songs.isEmpty {
            sections.append(
                CPListSection(
                    items: Array(songs),
                    header: "Songs",
                    sectionIndexTitle: nil
                )
            )
        }

        return CPListTemplate(title: node.name, sections: sections)
    }

    private func actionItem(
        title: String,
        symbol: String,
        action: @escaping () async -> Void
    ) -> CPListItem {
        let item = CPListItem(
            text: title,
            detailText: nil,
            image: UIImage(systemName: symbol)
        )

        item.handler = { _, completion in
            Task { @MainActor in
                await action()
                completion()
            }
        }

        return item
    }

    private func trackItem(_ track: PlaylistTrack, in node: PlaylistNode) -> CPListItem {
        let item = CPListItem(
            text: track.title,
            detailText: track.artistName,
            image: UIImage(systemName: "music.note")
        )

        item.handler = { [weak self] _, completion in
            Task { @MainActor in
                await self?.start(node, shuffled: false, startingAt: track)
                completion()
            }
        }

        applyArtwork(ArtworkCache.shared.artwork(for: track), to: item)

        return item
    }

    // MARK: - Playback

    private func start(
        _ node: PlaylistNode,
        shuffled: Bool,
        startingAt track: PlaylistTrack? = nil
    ) async {
        if shuffled && !playback.isShuffleOn {
            playback.toggleShuffle()
        }

        await playback.play(node: node, startingAt: track)

        if let message = playback.errorMessage {
            presentError(message)
            return
        }

        if playback.skippedTrackCount > 0 {
            print("[CarPlay] skipped tracks:", playback.skippedTrackCount)
        }

        showNowPlaying()
    }

    private func presentError(_ message: String) {
        guard let controller = interfaceController else { return }

        let alert = CPAlertTemplate(
            titleVariants: [String(message.prefix(80)), "Couldn't play"],
            actions: [
                CPAlertAction(title: "OK", style: .default) { _ in
                    controller.dismissTemplate(animated: true, completion: nil)
                }
            ]
        )

        controller.presentTemplate(alert, animated: true, completion: nil)
    }

    // MARK: - Queue tab

    private func reloadQueue() {
        queueTemplate.updateSections(queueSections())
    }

    private func queueSections() -> [CPListSection] {
        let queue = playback.player.queue
        let entries = Array(queue.entries)

        guard
            let current = queue.currentEntry,
            let index = entries.firstIndex(where: { $0.id == current.id })
        else {
            return []
        }

        let nowItem = CPListItem(
            text: current.title,
            detailText: current.subtitle
        )
        nowItem.isPlaying = true
        applyArtwork(current.artwork, to: nowItem)

        let upcoming = entries
            .dropFirst(index + 1)
            .prefix(max(itemLimit - 1, 0))
            .map { entry -> CPListItem in
                let item = CPListItem(
                    text: entry.title,
                    detailText: entry.subtitle
                )

                item.handler = { [weak self] _, completion in
                    Task { @MainActor in
                        guard let self else {
                            completion()
                            return
                        }

                        self.playback.player.queue.currentEntry = entry
                        try? await self.playback.player.play()
                        completion()
                    }
                }

                applyArtwork(entry.artwork, to: item)
                return item
            }

        var sections = [
            CPListSection(
                items: [nowItem],
                header: "Now Playing",
                sectionIndexTitle: nil
            )
        ]

        if !upcoming.isEmpty {
            sections.append(
                CPListSection(
                    items: Array(upcoming),
                    header: "Next",
                    sectionIndexTitle: nil
                )
            )
        }

        return sections
    }

    // MARK: - Artwork

    private func representativeArtwork(for node: PlaylistNode) -> Artwork? {
        for track in node.sortedTracks.prefix(10) {
            if let artwork = ArtworkCache.shared.artwork(for: track) {
                return artwork
            }
        }

        for child in node.sortedChildren {
            if let artwork = representativeArtwork(for: child) {
                return artwork
            }
        }

        return nil
    }

    private func applyArtwork(_ artwork: Artwork?, to item: CPListItem) {
        guard let artwork else { return }

        Task { @MainActor in
            if let image = await CarPlayArtworkLoader.shared.image(for: artwork) {
                item.setImage(image)
            }
        }
    }

    // MARK: - Navigation

    private func showNowPlaying() {
        guard
            let controller = interfaceController,
            controller.topTemplate !== CPNowPlayingTemplate.shared
        else {
            return
        }

        controller.pushTemplate(
            CPNowPlayingTemplate.shared,
            animated: true,
            completion: nil
        )
    }
    
    private func recentTracks(limit: Int) -> [PlaylistTrack] {
        var descriptor = FetchDescriptor<PlayEvent>(
            sortBy: [SortDescriptor(\.playedAt, order: .reverse)]
        )
        descriptor.fetchLimit = 60

        let events = (try? context.fetch(descriptor)) ?? []

        var seen = Set<String>()
        var result: [PlaylistTrack] = []

        for event in events {
            let key = "\(event.title)|\(event.artistName)"

            guard
                seen.insert(key).inserted,
                let track = localTrack(for: event, in: context),
                track.playlist != nil
            else {
                continue
            }

            result.append(track)

            if result.count == limit { break }
        }

        return result
    }

    private func recentRow(_ tracks: [PlaylistTrack]) -> CPListImageRowItem {
        let limited = Array(tracks.prefix(CPMaximumNumberOfGridImages))

        let elements = limited.map { track -> CPListImageRowItemRowElement in
            let artwork = ArtworkCache.shared.artwork(for: track)
            let cached = artwork.flatMap {
                CarPlayArtworkLoader.shared.cachedImage(for: $0)
            }

            if let artwork, cached == nil {
                Task { @MainActor in
                    if await CarPlayArtworkLoader.shared.image(for: artwork) != nil {
                        scheduleBrowseReload()
                    }
                }
            }

            return CPListImageRowItemRowElement(
                image: cached ?? placeholder(symbol: "music.note"),
                title: track.title,
                subtitle: track.artistName
            )
        }

        let row = CPListImageRowItem(
            text: nil,
            elements: elements,
            allowsMultipleLines: true
        )

        row.listImageRowHandler = { [weak self] _, index, completion in
            Task { @MainActor in
                if let self,
                   index < limited.count,
                   let node = limited[index].playlist {
                    await self.start(node, shuffled: false, startingAt: limited[index])
                }

                completion()
            }
        }

        return row
    }
}
