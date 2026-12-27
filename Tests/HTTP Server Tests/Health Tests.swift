import Async_Promise
import Byte
import HTTP
import HTTP_Server
import IETF_RFC_9110
import Synchronization
import Testing

@Suite struct `Health Tests` {
    func request(_ path: String, method: IETF.RFC.`9110`.Method = .get) -> IETF.RFC.`9110`.Message.Request<[Byte]> {
        IETF.RFC.`9110`.Message.Request(method: method, target: IETF.RFC.`9110`.Target(unchecked: path))
    }

    func passing(_ passing: Bool) -> HTTP.Server.Probe {
        HTTP.Server.Probe { passing }
    }

    @Test(.timeLimit(.minutes(1)))
    func `health answers 200 with an empty body while every probe passes`() async throws {
        let answer = try #require(await HTTP.Server.Health([passing(true), passing(true)]).answer(request("/health")))
        #expect(answer.status == .ok)
        #expect((answer.content ?? []).isEmpty)
    }

    @Test(.timeLimit(.minutes(1)), arguments: [[true, false], [false, true], [false, false]])
    func `health answers 503 when any probe fails`(passes: [Bool]) async throws {
        let answer = try #require(await HTTP.Server.Health(passes.map(passing)).answer(request("/health")))
        #expect(answer.status == .serviceUnavailable)
    }

    @Test(.timeLimit(.minutes(1)))
    func `health names the reason of the probe that fails`() async throws {
        let failing = HTTP.Server.Probe { "database: connection" }
        let answer = try #require(await HTTP.Server.Health([passing(true), failing]).answer(request("/health")))
        #expect(answer.status == .serviceUnavailable)
        #expect(answer.content == [Byte](utf8: "database: connection"))
    }

    @Test(.timeLimit(.minutes(1)))
    func `a probe that hangs gives 503 at its deadline`() async throws {
        let hanging = HTTP.Server.Probe(deadline: .milliseconds(100)) {
            do {
                try await Task.sleep(for: .seconds(60))
            } catch {}
            return true
        }
        let clock = ContinuousClock()
        let started = clock.now
        let answer = try #require(await HTTP.Server.Health([passing(true), hanging]).answer(request("/health")))
        #expect(answer.status == .serviceUnavailable)
        #expect(clock.now - started < .seconds(5))
    }

    @Test(.timeLimit(.minutes(1)))
    func `the liveness path answers 200 and touches no probe`() async throws {
        let touched = Touched()
        let probe = HTTP.Server.Probe {
            touched.flag.store(true, ordering: .sequentiallyConsistent)
            return false
        }
        let answer = try #require(await HTTP.Server.Health([probe]).answer(request("/health/live")))
        #expect(answer.status == .ok)
        let wasTouched = touched.flag.load(ordering: .sequentiallyConsistent)
        #expect(!wasTouched)
    }

    @Test(.timeLimit(.minutes(1)), arguments: ["/health", "/health/live"])
    func `health is neither cached nor indexed`(path: String) async throws {
        let answer = try #require(await HTTP.Server.Health([passing(true)]).answer(request(path)))
        #expect(answer.headers[.cacheControl].first?.description == "no-store")
        #expect(answer.headers.first { $0.name.description.lowercased() == "x-robots-tag" }?.value.description == "noindex")
    }

    @Test(.timeLimit(.minutes(1)))
    func `health answers HEAD and refuses a post`() async throws {
        #expect(await HTTP.Server.Health([passing(true)]).answer(request("/health", method: .head))?.status == .ok)
        #expect(await HTTP.Server.Health([passing(true)]).answer(request("/health", method: .post))?.status == .methodNotAllowed)
    }

    @Test(.timeLimit(.minutes(1)), arguments: ["/", "/healthy", "/health/other", "/apps"])
    func `any other path is not health's to answer`(path: String) async {
        #expect(await HTTP.Server.Health([passing(true)]).answer(request(path)) == nil)
    }

    @Test
    func `health with no probe answers 200`() async throws {
        let answer = try #require(await HTTP.Server.Health([]).answer(request("/health")))
        #expect(answer.status == .ok)
    }

    @Test
    func `health names no reason in the body of an answer to HEAD`() async throws {
        let answer = try #require(await HTTP.Server.Health([passing(false)]).answer(request("/health", method: .head)))
        #expect(answer.status == .serviceUnavailable)
        #expect((answer.content ?? []).isEmpty)
    }

    @Test
    func `a probe may take the longest time a duration can state`() async throws {
        let probe = HTTP.Server.Probe(deadline: Duration(attoseconds: .max)) { true }
        #expect(try #require(await HTTP.Server.Health([probe]).answer(request("/health"))).status == .ok)
    }

    @Test
    func `health answers as soon as one probe fails and ends those that still wait`() async throws {
        let waiting = HTTP.Server.Probe(deadline: .seconds(1_000_000)) {
            for await _ in AsyncStream<Never>.makeStream().stream {}
            return true
        }
        let answer = try #require(await HTTP.Server.Health([waiting, passing(false)]).answer(request("/health")))
        #expect(answer.status == .serviceUnavailable)
        #expect(answer.content == [Byte](utf8: "a probe failed"))
    }
}

final class Touched: Sendable {
    let flag = Atomic<Bool>(false)
}
