import Foundation

/// Decides the engagement filter value of a notification (plan 2.8).
///
/// Messages arrive in the account language, so structured fields are checked first. Atlassify's
/// English message rules run only when no structured rule matched. For other languages they do
/// not match, and the result is nil (unknown) instead of a wrong value.
public enum EngagementInference {
    public static func infer(_ item: NotificationItemDTO) -> Engagement? {
        let templateID = item.analyticsAttributes?.first { $0.key == "messageTemplateId" }?.value
        return infer(type: item.content.type, messageTemplateID: templateID, message: item.content.message)
    }

    public static func infer(type: String, messageTemplateID: String?, message: String) -> Engagement? {
        structured(type: type, messageTemplateID: messageTemplateID) ?? englishMessage(message)
    }

    /// Language-independent rules. Only values seen in real responses are listed; anything else
    /// falls through to the message rules.
    static func structured(type: String, messageTemplateID: String?) -> Engagement? {
        if type == "mentioned" { return .mention }
        switch messageTemplateID {
        case "jira-issue-mention": return .mention
        case "jira-issue-comment": return .comment
        default: return nil
        }
    }

    /// Atlassify `filters/engagement.ts`. Matches English messages only.
    static func englishMessage(_ message: String) -> Engagement? {
        if message.contains(" mentioned ") { return .mention }
        if message.contains(" replied ") { return .comment }
        if message.contains(/\ reacted.+to\ your\ /) { return .reaction }
        return nil
    }
}
