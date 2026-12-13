import AppKit
import Testing
@testable import PuffPuffApp

@MainActor struct CrestIconTests {
    @Test func templateIsNativeRetinaAndHasOpenFacialDetails() throws {
        let icon = try #require(PufferMenuMark.image())
        #expect(icon.isTemplate)
        #expect(icon.size == NSSize(width:20, height:18))
        #expect(icon.accessibilityDescription == "PuffPuff")
        let bitmaps = icon.representations.compactMap { $0 as? NSBitmapImageRep }
        #expect(bitmaps.map(\.pixelsWide).sorted() == [20,40])
        for rep in bitmaps {
            let scale = rep.pixelsWide/20
            #expect(rep.size == icon.size && rep.pixelsHigh == 18*scale)
            func opacity(_ x:Int,_ y:Int) -> CGFloat {
                rep.colorAt(x:x*scale,y:y*scale)?.alphaComponent ?? -1
            }
            #expect(opacity(0,0) == 0)
            #expect(opacity(10,5) > 0.95)
            #expect(opacity(6,8) < 0.15 && opacity(14,8) < 0.15)
            #expect(opacity(10,11) < 0.15)
            #expect(opacity(1,10) > 0.75 && opacity(18,10) > 0.75)
        }
    }

    @Test func inlineSymbolsDoNotDuplicateButtonLabels() throws {
        var silhouettes = Set<Data>()
        for glyph in [TideGlyph.tools,.guide,.papers,.drag] {
            let symbol = try #require(glyph.template())
            #expect(symbol.isTemplate && symbol.accessibilityDescription == nil)
            #expect(symbol.representations.count == 2)
            let rep = try #require(symbol.representations.last as? NSBitmapImageRep)
            silhouettes.insert(try #require(rep.representation(using:.png,properties:[:])))
        }
        #expect(silhouettes.count == 4)
    }
}
