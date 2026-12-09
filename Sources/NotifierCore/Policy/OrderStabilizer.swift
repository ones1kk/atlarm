import Foundation

/// Client-side grouping by product (plan 2.9).
public enum ProductGrouping {
    /// Groups in first-seen product order, or by product type string when `alphabetical`.
    public static func group(_ notifications: [AppNotification], alphabetical: Bool) -> [(product: Product, notifications: [AppNotification])] {
        var order: [Product] = []
        var byProduct: [Product: [AppNotification]] = [:]
        for n in notifications {
            if byProduct[n.product] == nil { order.append(n.product) }
            byProduct[n.product, default: []].append(n)
        }
        if alphabetical { order.sort() }
        return order.map { ($0, byProduct[$0]!) }
    }
}

/// Assigns a stable `order` right after a fetch (plan 2.9).
///
/// Account order → product group order (when grouping by product) → server order. The UI sorts
/// by `order`, so rows keep their place when some are removed or restored by read actions.
public enum OrderStabilizer {
    public static func assignOrder(_ feeds: inout [AccountFeed], groupByProduct: Bool, alphabetical: Bool) {
        var next = 0
        for index in feeds.indices {
            var notifications = feeds[index].notifications
            if groupByProduct {
                notifications = ProductGrouping.group(notifications, alphabetical: alphabetical).flatMap(\.notifications)
            }
            for i in notifications.indices {
                notifications[i].order = next
                next += 1
            }
            feeds[index].notifications = notifications
        }
    }
}
