import Async_Promise
import Byte
import HTTP
import HTTP_Health
import HTTP_Server
import RFC_9110
import Synchronization
import Testing

@Suite struct `Health Tests` {
    func request(_ path: String, method: IETF.RFC.`9110`.Method = .get) -> IETF.RFC.`9110`.Message.Request<[Byte]> {
        IETF.RFC.`9110`.Message.Request(method: method, target: IETF.RFC.`9110`.Target(unchecked: path))
    }

    func passing(_ passing: Bool) -> HTTP.Server.Health.Probe {
        HTTP.Server.Health.Probe { passing }
    }

    @Test
    func `health answers 200 with an empty body while every probe passes`() async throws {
        let answer = try #require(await HTTP.Server.Health([passing(true), passing(true)]).answer(request("/health")))
        #expect(answer.status == .ok)
        #expect((answer.content ?? []).isEmpty)
    }

    @Test(arguments: [[true, false], [false, true], [false, false]])
    func `health answers 503 when any probe fails`(passes: [Bool]) async throws {
        let answer = try #require(await HTTP.Server.Health(passes.map(passing)).answer(request("/health")))
        #expect(answer.status == .serviceUnavailable)
    }

    @Test
    func `a probe that hangs, ignoring cancellation, gives 503 at its deadline`() async throws {
        let release = Async.Gate()
        let hanging = HTTP.Server.Health.Probe(deadline: .milliseconds(100)) {
            await release.wait()
            return true
        }
        let clock = ContinuousClock()
        let started = clock.now
        let answer = try #require(await HTTP.Server.Health([passing(true), hanging]).answer(request("/health")))
        #expect(answer.status == .serviceUnavailable)
        #expect(clock.now - started < .seconds(5))
        release.open()
    }

    @Test
    func `the liveness path answers 200 and touches no probe`() async throws {
        let touched = Touched()
        let probe = HTTP.Server.Health.Probe {
            touched.flag.store(true, ordering: .sequentiallyConsistent)
            return false
        }
        let answer = try #require(await HTTP.Server.Health([probe]).answer(request("/health/live")))
        #expect(answer.status == .ok)
        let wasTouched = touched.flag.load(ordering: .sequentiallyConsistent)
        #expect(!wasTouched)
    }

    @Test(arguments: ["/health", "/health/live"])
    func `health is neither cached nor indexed`(path: String) async throws {
        let answer = try #require(await HTTP.Server.Health([passing(true)]).answer(request(path)))
        #expect(answer.headers[.cacheControl].first?.description == "no-store")
        #expect(answer.headers.first { $0.name.description.lowercased() == "x-robots-tag" }?.value.description == "noindex")
    }

    @Test
    func `health answers HEAD and refuses a post`() async throws {
        #expect(await HTTP.Server.Health([passing(true)]).answer(request("/health", method: .head))?.status == .ok)
        #expect(await HTTP.Server.Health([passing(true)]).answer(request("/health", method: .post))?.status == .methodNotAllowed)
    }

    @Test(arguments: ["/", "/healthy", "/health/other", "/apps"])
    func `any other path is not health's to answer`(path: String) async {
        #expect(await HTTP.Server.Health([passing(true)]).answer(request(path)) == nil)
    }
}

final class Touched: Sendable {
    let flag = Atomic<Bool>(false)
}
