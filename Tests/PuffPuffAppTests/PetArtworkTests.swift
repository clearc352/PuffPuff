import AppKit
import Testing

@MainActor struct PetArtworkTests {
    private var source:URL {URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()}
    @Test func appContainsFinderAndRetinaSizesAndSettingsHasItsOwnPortrait() throws {
        let d=source.appendingPathComponent("artwork")
        let app=try #require(NSImage(contentsOf:d.appendingPathComponent("PuffPuff.icns")))
        let sizes=Set(app.representations.map(\.pixelsWide))
        for s in [16,32,64,128,256,512,1024] {#expect(sizes.contains(s))}
        let data=try Data(contentsOf:d.appendingPathComponent("PuffPuffSettings.png"))
        let image=try #require(NSBitmapImageRep(data:data))
        #expect(image.pixelsWide==256 && image.pixelsHigh==256 && image.hasAlpha)
        #expect(try #require(image.colorAt(x:0,y:0)).alphaComponent<0.05)
        #expect(try #require(image.colorAt(x:128,y:128)).alphaComponent>0.95)
    }
}
