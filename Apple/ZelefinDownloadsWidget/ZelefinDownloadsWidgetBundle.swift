import SwiftUI
import WidgetKit

@main
struct ZelefinDownloadsWidgetBundle: WidgetBundle {
    var body: some Widget {
        DownloadLiveActivityWidget()
        ContinueWatchingWidget()
        StatsWidget()
        SessionsWidget()
    }
}
