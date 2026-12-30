// Single-threaded teaching model. No app or URL scheme required.
import Foundation

protocol Playback {
    func resume(_ video: Int) -> String
}

struct Preview: Playback {
    let account: Int
    func resume(_ video: Int) -> String { "user=\(account), video=\(video)" }
}

struct Detail {
    let video: Int
    let player: any Playback
    func appear() -> String { player.resume(video) }
}

struct Request {
    let generation: Int
    let video: Int
}

final class Router {
    private var generation = 0
    private var pending: Request?
    private var factory: ((Int) -> any Playback)?

    func register(_ make: @escaping (Int) -> any Playback) -> Bool {
        guard factory == nil else { return false }
        factory = make
        return true
    }

    // A newly accepted request supersedes the pending login continuation.
    func begin(video: Int) -> Request? {
        guard video > 0 else { return nil }
        generation += 1
        let request = Request(generation: generation, video: video)
        pending = request
        return request
    }

    func cancel() { pending = nil }

    func finish(_ request: Request, account: Int?) -> String {
        guard let saved = pending, saved.generation == request.generation,
              saved.video == request.video else { return "expired" }
        pending = nil
        guard let account, account > 0 else { return "signed out" }
        guard let factory else { return "unavailable" }
        return Detail(video: saved.video, player: factory(account)).appear()
    }
}

let router = Router()
var builds = 0
precondition(router.begin(video: 0) == nil)
precondition(router.finish(router.begin(video: 10)!, account: 7) == "unavailable")
precondition(router.register { account in
    builds += 1
    return Preview(account: account)
})
precondition(!router.register { _ in Preview(account: 999) })
let first = router.begin(video: 11)!
let second = router.begin(video: 12)!
precondition(router.finish(first, account: 7) == "expired")
precondition(builds == 0)
precondition(router.finish(second, account: 7) == "user=7, video=12")
precondition(router.finish(second, account: 7) == "expired")
let interrupted = router.begin(video: 13)!
router.cancel()
precondition(router.finish(interrupted, account: 8) == "expired")
precondition(router.finish(router.begin(video: 14)!, account: nil) == "signed out")
precondition(router.finish(router.begin(video: 15)!, account: 8) == "user=8, video=15")
precondition(builds == 2)
print("PASS: only 7/12 and 8/15 reached Detail, \(builds) service instances")
