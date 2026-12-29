import SwiftUI
import WidgetKit
import AppIntents

struct CombinedUsageWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "CairnCombinedUsage", intent: UsageConfigurationIntent.self, provider: UsageTimelineProvider()) { entry in
            UsageWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Across Your Macs")
        .description(WidgetGalleryCopy.acrossYourMacs)
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryInline, .accessoryCircular, .accessoryRectangular])
    }
}

struct MenuBarsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "CairnMenuBars", provider: BarsTimelineProvider()) { entry in
            BarsWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Priority Bars")
        .description(WidgetGalleryCopy.priorityBars)
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryInline, .accessoryCircular, .accessoryRectangular])
    }
}

#Preview("Usage Widget - Small", as: .systemSmall) {
    CombinedUsageWidget()
} timeline: {
    UsageEntry.sample()
}

#Preview("Usage Widget - Medium", as: .systemMedium) {
    CombinedUsageWidget()
} timeline: {
    UsageEntry.sample()
}

#Preview("Usage Widget - Inline", as: .accessoryInline) {
    CombinedUsageWidget()
} timeline: {
    UsageEntry.sample()
}

#Preview("Usage Widget - Circular", as: .accessoryCircular) {
    CombinedUsageWidget()
} timeline: {
    UsageEntry.sample()
}

#Preview("Usage Widget - Rectangular", as: .accessoryRectangular) {
    CombinedUsageWidget()
} timeline: {
    UsageEntry.sample()
}

#Preview("Bars Widget - Small", as: .systemSmall) {
    MenuBarsWidget()
} timeline: {
    BarsEntry.sample()
}

#Preview("Bars Widget - Medium", as: .systemMedium) {
    MenuBarsWidget()
} timeline: {
    BarsEntry.sample()
}

#Preview("Bars Widget - Inline", as: .accessoryInline) {
    MenuBarsWidget()
} timeline: {
    BarsEntry.sample()
}

#Preview("Bars Widget - Circular", as: .accessoryCircular) {
    MenuBarsWidget()
} timeline: {
    BarsEntry.sample()
}

#Preview("Bars Widget - Rectangular", as: .accessoryRectangular) {
    MenuBarsWidget()
} timeline: {
    BarsEntry.sample()
}
