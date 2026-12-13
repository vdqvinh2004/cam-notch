import AppKit
import SwiftUI

private struct Sections: View {
    var body: some View {
        ForEach(0..<5) { section in
            Section("Section \(section)") {
                ForEach(0..<8) { row in Toggle("Row \(row)", isOn: .constant(false)) }
            }
        }
    }
}
@main private enum Probe {
    @MainActor static func main() {
        NSApplication.shared.setActivationPolicy(.prohibited)
        inspect("form", Form { Sections() }.formStyle(.grouped))
        inspect("scroll-form", ScrollView { Form { Sections() }.formStyle(.grouped) })
        inspect("scroll-fixed-form", ScrollView { Form { Sections() }.formStyle(.grouped).fixedSize(horizontal: false, vertical: true) })
    }
    @MainActor static func inspect<V: View>(_ label: String, _ root: V) {
        let host = NSHostingView(rootView: root)
        let window = NSWindow(contentRect: NSRect(x: -10000,y: -10000,width:530,height:520), styleMask:.borderless, backing:.buffered, defer:false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        print(label, "host", host.frame, "fitting", host.fittingSize)
        var scrollViews: [NSScrollView] = []
        func walk(_ view: NSView, depth: Int = 0) {
            if let scroll = view as? NSScrollView {
                scrollViews.append(scroll)
                print("SCROLL", String(describing:type(of:view)), "viewport", scroll.contentView.bounds, "document", scroll.documentView?.frame as Any)
            }
            for child in view.subviews { walk(child, depth: depth+1) }
        }
        walk(host)
        guard let scroll = scrollViews.first, let document = scroll.documentView else { preconditionFailure("Missing scroll owner") }
        let maximum = document.frame.height - scroll.contentView.bounds.height
        precondition(maximum > 100, "Fixture must overflow")
        scroll.contentView.scroll(to: NSPoint(x: 0, y: maximum))
        scroll.reflectScrolledClipView(scroll.contentView)
        precondition(scroll.contentView.bounds.minY > 100, "Native viewport must reach lower content")
        if label == "form" { precondition(scrollViews.count == 1, "Form must own one native scroller") }
        print("PASS", label, "native lower-content offset", scroll.contentView.bounds.minY, "scroll owners", scrollViews.count)
        window.close()
    }
}
