import Foundation
import Testing
@testable import NotifierCore

@Suite("ProductInference")
struct ProductInferenceTests {
    struct Row: Sendable, CustomTestStringConvertible {
        var registration: String?
        var sub: String?
        var message = "x"
        var expected: ProductInference.Rule
        var testDescription: String { "\(registration ?? "nil")/\(sub ?? "nil")/\(message)" }
    }

    @Test("Rule table (plan 2.6)", arguments: [
        Row(registration: "bitbucket", expected: .product(.bitbucket)),
        Row(registration: "Bitbucket", expected: .product(.bitbucket)),
        Row(registration: "compass", expected: .product(.compass)),
        Row(registration: "confluence", expected: .product(.confluence)),
        Row(registration: "jira", sub: "core", expected: .product(.jira)),
        Row(registration: "jira", sub: "Software", expected: .product(.jira)),
        Row(registration: "jira", sub: "servicedesk", expected: .product(.jiraServiceManagement)),
        Row(registration: "jira", sub: "product-discovery", expected: .needsJiraProjectType),
        Row(registration: "jira", sub: nil, expected: .needsJiraProjectType),
        Row(registration: "opsgenie", expected: .product(.jiraServiceManagement)),
        Row(registration: "people-and-teams-collective", expected: .product(.teams)),
        Row(registration: "post-office", message: "Rovo Dev session is waiting for your input", expected: .product(.rovoDev)),
        Row(registration: "post-office", message: "Review AI generated code", expected: .product(.rovoDev)),
        Row(registration: "post-office", message: "Rovo Dev has created a pull request in repo", expected: .product(.bitbucket)),
        Row(registration: "post-office", message: "Welcome", expected: .product(.atlassian)),
        Row(registration: "rovo", expected: .product(.rovo)),
        Row(registration: "team-central", expected: .product(.home)),
        Row(registration: "something-else", expected: .product(.atlassian)),
        Row(registration: nil, expected: .product(.atlassian)),
    ])
    func rule(row: Row) {
        #expect(ProductInference.rule(registrationProduct: row.registration, subProduct: row.sub, message: row.message) == row.expected)
    }

    @Test("Jira project type mapping", arguments: [
        ("product_discovery", Product.jiraProductDiscovery),
        ("service_desk", .jiraServiceManagement),
        ("software", .jira),
        ("business", .jira),
    ])
    func jiraType(key: String, expected: Product) {
        #expect(ProductInference.product(forJiraProjectType: key) == expected)
    }

    @Test("Jira without resolver falls back to jira")
    func jiraNoResolver() async {
        let item = makeItem(id: "n", attributes: [.init(key: "registrationProduct", value: "jira")])
        #expect(await ProductInference().infer(item.headNotification) == .jira)
    }

    @Test("Jira with empty path is jira without calling the resolver")
    func jiraEmptyPath() async {
        let resolver = RecordingResolver(answer: "service_desk")
        let item = makeItem(id: "n", path: [], attributes: [.init(key: "registrationProduct", value: "jira")])
        #expect(await ProductInference(jiraResolver: resolver).infer(item.headNotification) == .jira)
        #expect(resolver.calls.isEmpty)
    }

    @Test("Jira resolver receives host and project key from path[0]")
    func jiraResolver() async {
        let resolver = RecordingResolver(answer: "product_discovery")
        let item = makeItem(
            id: "n",
            path: [LinkedObjectDTO(title: "IDEA-12", url: "https://example.atlassian.net/browse/IDEA-12")],
            attributes: [.init(key: "registrationProduct", value: "jira")])
        #expect(await ProductInference(jiraResolver: resolver).infer(item.headNotification) == .jiraProductDiscovery)
        #expect(resolver.calls == ["example.atlassian.net|IDEA"])
    }

    @Test("Jira resolver failure is jira")
    func jiraResolverFailure() async {
        let resolver = RecordingResolver(answer: nil)
        let item = makeItem(id: "n", attributes: [.init(key: "registrationProduct", value: "jira")])
        #expect(await ProductInference(jiraResolver: resolver).infer(item.headNotification) == .jira)
    }
}

final class RecordingResolver: JiraProjectTypeResolving, @unchecked Sendable {
    let answer: String?
    private let lock = NSLock()
    private var _calls: [String] = []
    var calls: [String] { lock.withLock { _calls } }
    init(answer: String?) { self.answer = answer }
    func projectTypeKey(siteHostname: String, projectKey: String) async -> String? {
        lock.withLock { _calls.append("\(siteHostname)|\(projectKey)") }
        return answer
    }
}

@Suite("NotificationTransformer")
struct TransformerTests {
    @Test("Maps every field (plan 2.5)")
    func mapping() async {
        let item = makeItem(
            id: "n1", timestamp: "2026-12-08T10:15:30.123Z", message: "User B mentioned you",
            url: "https://example.atlassian.net/browse/PROJ-1?c=1",
            entity: LinkedObjectDTO(title: "Sample issue title", iconUrl: "https://example.com/i.png", url: "https://example.atlassian.net/browse/PROJ-1"),
            path: [LinkedObjectDTO(title: "PROJ-1", url: "https://example.atlassian.net/browse/PROJ-1"), LinkedObjectDTO(title: "ignored")],
            actor: ActorDTO(displayName: "User B", avatarURL: "https://example.com/avatar.png"),
            category: .watching, groupId: "g1", groupSize: 2, additionalActors: [ActorDTO(displayName: "User C")])

        let n = await NotificationTransformer().transform([item], accountKey: "user@example.com", cloudIDs: ["n1": "cloud-1"])[0]
        #expect(n.id == "n1")
        #expect(n.accountKey == "user@example.com")
        #expect(n.message == "User B mentioned you")
        #expect(n.readState == .unread)
        #expect(abs(n.updatedAt.timeIntervalSince1970 - 1_796_724_930.123) < 0.001)
        #expect(n.type == "sample")
        #expect(n.url == "https://example.atlassian.net/browse/PROJ-1?c=1")
        #expect(n.path == LinkedObject(title: "PROJ-1", url: "https://example.atlassian.net/browse/PROJ-1"))
        #expect(n.entity == LinkedObject(title: "Sample issue title", url: "https://example.atlassian.net/browse/PROJ-1", iconURL: "https://example.com/i.png"))
        #expect(n.category == .watching)
        #expect(n.actor == NotificationActor(displayName: "User B", avatarURL: URL(string: "https://example.com/avatar.png")))
        #expect(n.product == .jira)
        #expect(n.group == NotificationGroup(id: "g1", size: 2, additionalActors: [NotificationActor(displayName: "User C")]))
        #expect(n.cloudID == "cloud-1")
    }

    @Test("Null optionals")
    func nulls() {
        let item = makeItem(id: "n1", url: nil, entity: nil, path: nil, actor: nil, attributes: nil)
        let n = NotificationTransformer.transform(item, accountKey: "k", product: .atlassian)
        #expect(n.url == nil)
        #expect(n.entity == nil)
        #expect(n.path == nil)
        #expect(n.actor == NotificationActor())
    }

    @Test("Timestamps with and without fractional seconds")
    func timestamps() {
        #expect(TimestampParser.parse("2026-12-08T10:15:30Z") == Date(timeIntervalSince1970: 1_796_724_930))
        #expect(TimestampParser.parse("2026-12-08T10:15:30.500Z") == Date(timeIntervalSince1970: 1_796_724_930.5))
        #expect(TimestampParser.parse("2026-12-08T19:15:30+09:00") == Date(timeIntervalSince1970: 1_796_724_930))
        #expect(TimestampParser.parse("yesterday") == nil)
    }
}

@Suite("ProductDisplayRules")
struct DisplayRuleTests {
    @Test("Default body is entity title, else empty")
    func defaultBody() {
        #expect(ProductDisplayRules.bodyLine(makeNotification(entity: LinkedObject(title: "Sample issue title"))) == "Sample issue title")
        #expect(ProductDisplayRules.bodyLine(makeNotification(entity: nil)) == "")
    }

    @Test("Rovo Dev body appends the last URL path segment")
    func rovoDevBody() {
        let n = makeNotification(message: "Rovo Dev session is waiting for your input", product: .rovoDev,
                                 url: "https://example.atlassian.net/rovodev/sessions/session-42")
        #expect(ProductDisplayRules.bodyLine(n) == "Rovo Dev session is waiting for your input for session-42")
    }

    @Test("Default footer is path title, else product name")
    func defaultFooter() {
        #expect(ProductDisplayRules.footerLine(makeNotification(product: .confluence, path: LinkedObject(title: "Sample space"))) == "Sample space")
        #expect(ProductDisplayRules.footerLine(makeNotification(product: .confluence, path: nil)) == "Confluence")
    }

    @Test("Bitbucket footer is workspace/repository from the entity URL")
    func bitbucketFooter() {
        let n = makeNotification(product: .bitbucket,
                                 entity: LinkedObject(url: "https://bitbucket.org/example-workspace/example-repo/pull-requests/1"))
        #expect(ProductDisplayRules.footerLine(n) == "example-workspace/example-repo")
        #expect(ProductDisplayRules.footerLine(makeNotification(product: .bitbucket, entity: nil)) == "")
    }

    @Test("Home footer for goal and project paths")
    func homeFooter() {
        let goal = makeNotification(product: .home, path: LinkedObject(title: " Goals Sample goal", url: "https://home.atlassian.com/o/x/s/y/goal/GOAL-1/about"))
        #expect(ProductDisplayRules.footerLine(goal) == "GOAL-1  Sample goal")
        let project = makeNotification(product: .home, path: LinkedObject(title: "Atlassian Home Sample", url: "https://home.atlassian.com/project/PROJ-9/about"))
        #expect(ProductDisplayRules.footerLine(project) == "PROJ-9 Sample")
        let other = makeNotification(product: .home, path: LinkedObject(title: "Other", url: "https://home.atlassian.com/other"))
        #expect(ProductDisplayRules.footerLine(other) == "Other")
    }

    @Test("Compass scorecard uses a square avatar and automation actor")
    func compass() {
        let scorecard = makeNotification(message: "Your component failed a scorecard", product: .compass)
        #expect(ProductDisplayRules.avatarShape(scorecard) == .square)
        #expect(ProductDisplayRules.actorKind(scorecard) == .automation)
        let other = makeNotification(message: "Component updated", product: .compass)
        #expect(ProductDisplayRules.avatarShape(other) == .circle)
        #expect(ProductDisplayRules.actorKind(other) == .user)
    }

    @Test("Actor kind rules (plan 2.7)")
    func actorKinds() {
        #expect(ProductDisplayRules.actorKind(makeNotification(actorName: nil)) == .automation)
        #expect(ProductDisplayRules.actorKind(makeNotification(actorName: "")) == .automation)
        #expect(ProductDisplayRules.actorKind(makeNotification(actorName: "Automation for Jira")) == .automation)
        #expect(ProductDisplayRules.actorKind(makeNotification(product: .rovo)) == .rovo)
        #expect(ProductDisplayRules.actorKind(makeNotification(product: .rovoDev)) == .rovo)
        #expect(ProductDisplayRules.actorKind(makeNotification(product: .bitbucket, actorName: "Rovo Dev")) == .rovo)
        #expect(ProductDisplayRules.actorKind(makeNotification(message: "Rovo Dev has created a pull request", product: .bitbucket)) == .rovo)
        #expect(ProductDisplayRules.actorKind(makeNotification(product: .bitbucket)) == .user)
        #expect(ProductDisplayRules.actorKind(makeNotification(product: .jira)) == .user)
    }

    @Test("System notification body appends entity title")
    func systemBody() {
        let n = makeNotification(product: .jira, entity: LinkedObject(title: "Sample issue title"), path: LinkedObject(title: "PROJ-1"))
        #expect(ProductDisplayRules.systemNotificationBody(n) == "PROJ-1: Sample issue title")
        #expect(ProductDisplayRules.systemNotificationBody(makeNotification(product: .jira)) == "Jira")
    }

    @Test("Group summary text")
    func groupSummary() {
        #expect(GroupSummary(NotificationGroup(id: "g", size: 1)) == nil)
        #expect(GroupSummary(NotificationGroup(id: "g", size: 2))?.englishText == "+1 other update")
        #expect(GroupSummary(NotificationGroup(id: "g", size: 3, additionalActors: [.init(displayName: "User B")]))?.englishText
                == "+2 updates from User B")
        #expect(GroupSummary(NotificationGroup(id: "g", size: 2, additionalActors: [.init(displayName: "User B"), .init(displayName: "User C")]))?.englishText
                == "+1 update from User B and others")
    }
}

@Suite("NotificationLinkResolver")
struct LinkResolverTests {
    @Test("entity.url, then content.url, then My Notifications")
    func order() {
        let both = makeNotification(url: "https://example.atlassian.net/a", entity: LinkedObject(url: "https://example.atlassian.net/b"))
        #expect(NotificationLinkResolver.url(for: both).absoluteString == "https://example.atlassian.net/b")
        let contentOnly = makeNotification(url: "https://example.atlassian.net/a")
        #expect(NotificationLinkResolver.url(for: contentOnly).absoluteString == "https://example.atlassian.net/a")
        #expect(NotificationLinkResolver.url(for: makeNotification()) == NotificationLinkResolver.myNotificationsURL)
    }

    @Test("Rejects non-https, missing host and user info", arguments: [
        "http://example.atlassian.net/a",
        "javascript:alert(1)",
        "file:///etc/passwd",
        "https:///nohost",
        "https://user:pass@example.atlassian.net/a",
        "https://user@example.atlassian.net/a",
        "not a url",
    ])
    func rejects(candidate: String) {
        let n = makeNotification(url: candidate, entity: LinkedObject(url: candidate))
        #expect(NotificationLinkResolver.url(for: n) == NotificationLinkResolver.myNotificationsURL)
    }

    @Test("Falls through an unsafe entity URL to a safe content URL")
    func fallsThrough() {
        let n = makeNotification(url: "https://example.atlassian.net/a", entity: LinkedObject(url: "http://example.atlassian.net/b"))
        #expect(NotificationLinkResolver.url(for: n).absoluteString == "https://example.atlassian.net/a")
    }
}

@Suite("EngagementInference")
struct EngagementInferenceTests {
    @Test("Structured fields decide first, whatever the message language", arguments: [
        ("mentioned", "jira-issue-mention", Engagement.mention),
        ("mentioned", nil, .mention),
        ("created", "jira-issue-mention", .mention),
        ("created", "jira-issue-comment", .comment),
    ] as [(String, String?, Engagement)])
    func structured(type: String, templateID: String?, expected: Engagement) {
        #expect(EngagementInference.infer(type: type, messageTemplateID: templateID, message: "Sample localized message") == expected)
    }

    @Test("English message rules when no structured rule matches (Atlassify filters/engagement.ts)", arguments: [
        ("User B mentioned you on an issue", Engagement?.some(.mention)),
        ("User B replied to your comment", .comment),
        ("User B reacted with 👍 to your comment", .reaction),
        ("User B updated an issue", nil),
    ])
    func english(message: String, expected: Engagement?) {
        #expect(EngagementInference.infer(type: "updated", messageTemplateID: "jira-issue-update", message: message) == expected)
    }

    @Test("Unknown structured values and a non-English message give nil, not a guess")
    func unknown() {
        #expect(EngagementInference.infer(type: "updated", messageTemplateID: "jira-issue-update", message: "Sample localized message") == nil)
        #expect(EngagementInference.infer(type: "created", messageTemplateID: nil, message: "Sample localized message") == nil)
    }

    @Test("The transformer reads messageTemplateId from analyticsAttributes")
    func transformer() async {
        let item = makeItem(id: "n1", message: "Sample localized message", attributes: [
            .init(key: "messageTemplateId", value: "jira-issue-comment"),
            .init(key: "registrationProduct", value: "jira"),
        ])
        let n = await NotificationTransformer().transform([item], accountKey: "k")[0]
        #expect(n.engagement == .comment)
    }
}
