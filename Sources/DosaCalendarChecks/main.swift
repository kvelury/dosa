import DosaKit
import Foundation

@main
enum DosaCalendarChecks {
    static func main() {
        let failures = CalendarSelfChecks.run() + TypographySelfChecks.run() + ContrastSelfChecks.run() + MarkdownFormattingSelfChecks.run()
            + ModelCatalogSelfChecks.run()
        if failures > 0 {
            fputs("\(failures) check(s) failed.\n", stderr)
            exit(1)
        }
        print("All checks passed.")
    }
}
