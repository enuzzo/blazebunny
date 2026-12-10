import SwiftUI
import BlazebunnyCore

/// The question asked before a library downloads all its online-only files.
struct OnlineOnlyPrompt: Equatable {
    var count: Int
    var bytes: Int64
}

/// Online-only files (`OnlineOnly`): listed with what the file system says, read only when the user
/// opens one, asks for one, or asks for the whole library. Never downloaded behind the user's back.
extension LibraryModel {
    /// Downloads wait on the network for as long as it takes: on their own threads, never on the
    /// cooperative pool that grid reloads and previews share.
    private static let downloads = DispatchQueue(label: "blazebunny.cloud-download", qos: .userInitiated, attributes: .concurrent)

    /// Asks before downloading the library's online-only files: how many, and how much.
    func askToDownloadOnlineOnly() {
        guard let lib = library else { return }
        Task.detached(priority: .userInitiated) { [weak self] in
            guard let s = try? lib.index.onlineOnlySummary(), s.count > 0 else { return }
            await MainActor.run {
                guard let self, self.library === lib else { return }
                self.onlineOnlyPrompt = OnlineOnlyPrompt(count: s.count, bytes: s.bytes)
            }
        }
    }

    /// Turns downloading on (the files waiting are read by a new scan) or off (new online-only files
    /// wait again; those already read keep what was read). Either way a scan running starts again, so
    /// it follows the new choice at once: turned off, it stops downloading.
    func setDownloadsOnlineOnly(_ on: Bool) {
        guard let lib = library else { return }
        downloadsOnlineOnly = on
        let previous = downloadSettingTask
        downloadSettingTask = Task.detached(priority: .userInitiated) { [weak self] in
            // A quick on and off are written in the order they were made.
            await previous?.value
            try? lib.index.setDownloadsOnlineOnly(on)
            await MainActor.run {
                guard let self, self.library === lib else { return }
                let scanning = self.progress != nil && !self.scanFinished
                if on || scanning { self.rescan() }
            }
        }
    }

    /// The viewer downloads the image it rests on, not every image arrowed through.
    func fetchWhenSettled(_ id: Int64) {
        viewerFetchTask?.cancel()
        viewerFetchTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled, let self, self.viewerOpen, self.selection.last == id else { return }
            self.fetchFromCloud(id)
        }
    }

    /// Downloads one file the user opened or asked for, then reads it like any other: its thumbnail
    /// first. Nothing happens if it is already on its way.
    func fetchFromCloud(_ id: Int64) {
        guard let lib = library, !fetching.contains(id),
              let relPath = grid.position(ofID: id).map({ grid.items[$0].relPath }) ?? detail.flatMap({ $0.id == id ? $0.relPath : nil })
        else { return }
        let url = lib.root.appendingPathComponent(relPath)
        fetching.insert(id)
        Task { @MainActor [weak self] in
            let (here, released) = await withCheckedContinuation { (c: CheckedContinuation<(Bool, Int), Never>) in
                Self.downloads.async {
                    let here = OnlineOnly.download(url)
                    c.resume(returning: (here, here ? (try? lib.index.releaseOnline(ids: [id])) ?? 0 : 0))
                }
            }
            guard let self, self.library === lib else { return }
            self.fetching.remove(id)
            guard here else {
                self.errorMessage = "“\(url.lastPathComponent)” could not be downloaded. Check the connection and try again."
                return
            }
            if self.onlineOnlyIDs.contains(id) { self.onlineOnlyIDs.remove(id) }
            // A file read before the cloud freed it has nothing new to read.
            guard released > 0 else { return }
            if self.selection.last == id { self.loadDetail(id) }
            self.readFetched(id)
        }
    }

    /// A downloaded file is pending again: a scan running reads it (its thumbnail first), or a new one does.
    private func readFetched(_ id: Int64) {
        if scanFinished || progress == nil { rescan() }
        thumbnails.prioritize([id])
    }
}
