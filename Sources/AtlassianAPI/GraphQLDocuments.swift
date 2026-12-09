/// GraphQL documents sent to the Atlassian notifications API.
///
/// Copied verbatim from docs/plan.md Appendix A.1–A.2 (adapted from Atlassify).
/// Do not change fields or arguments: the API has undocumented behavior tied to them
/// (for example, `bodyItems` must stay in `myNotifications` so that Confluence
/// "shared a page with you" notifications are not dropped).
public enum GraphQLDocuments {
    public static let me = """
    query Me {
      me {
        user {
          accountId
          name
          picture
        }
      }
    }
    """

    public static let myNotifications = """
    query MyNotifications($readState: InfluentsNotificationReadState, $flat: Boolean = true, $first: Int, $after: String, $collabContextRoutingAri: String) {
      notifications {
        unseenNotificationCount(collabContextRoutingAri: $collabContextRoutingAri)
        notificationFeed(
          flat: $flat
          first: $first
          after: $after
          filter: { readStateFilter: $readState }
          collabContextRoutingAri: $collabContextRoutingAri
        ) {
          pageInfo {
            hasNextPage
            endCursor
          }
          nodes {
            ...AtlassianNotification
          }
        }
      }
    }
    fragment AtlassianNotification on InfluentsNotificationHeadItem {
      groupId
      groupSize
      additionalActors {
        displayName
        avatarURL
      }
      headNotification {
        ...AtlassianHeadNotification
      }
    }
    fragment AtlassianHeadNotification on InfluentsNotificationItem {
      notificationId
      timestamp
      readState
      category
      content {
        type
        message
        url
        bodyItems {
          appearance
          author {
            actorType
            ari
            avatarURL
            displayName
          }
          document {
            data
            format
          }
        }
        entity {
          title
          iconUrl
          url
        }
        path {
          title
          iconUrl
          url
        }
        actor {
          displayName
          avatarURL
        }
      }
      analyticsAttributes {
        key
        value
      }
    }
    """

    public static let notificationsByGroupId = """
    query RetrieveNotificationsByGroupId($groupId: String!, $first: Int, $readState: InfluentsNotificationReadState, $collabContextRoutingAri: String) {
      notifications {
        notificationGroup(
          groupId: $groupId
          first: $first
          filter: { readStateFilter: $readState }
          collabContextRoutingAri: $collabContextRoutingAri
        ) {
          nodes {
            ...GroupNotificationDetails
          }
        }
      }
    }
    fragment GroupNotificationDetails on InfluentsNotificationItem {
      notificationId
      readState
    }
    """

    public static let markAsRead = """
    mutation MarkAsRead($notificationIDs: [String!]!, $collabContextRoutingAri: String) {
      notifications {
        markNotificationsByIdsAsRead(
          ids: $notificationIDs
          collabContextRoutingAri: $collabContextRoutingAri
        )
      }
    }
    """

    public static let markAsUnread = """
    mutation MarkAsUnread($notificationIDs: [String!]!, $collabContextRoutingAri: String) {
      notifications {
        markNotificationsByIdsAsUnread(
          ids: $notificationIDs
          collabContextRoutingAri: $collabContextRoutingAri
        )
      }
    }
    """

    public static let cloudIDsForHostnames = """
    query RetrieveCloudIDsForHostnames($hostNames: [String!]!) {
      tenantContexts(hostNames: $hostNames) {
        cloudId
        hostName
      }
    }
    """
}
