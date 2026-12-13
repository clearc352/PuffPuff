import AppKit
import Testing
import PuffPuffInteraction
@testable import PuffPuffApp

@MainActor struct PetInteractionGuideTests {
    typealias G = GuideStoryboard
    private var artwork:URL {
        URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("artwork")
    }

    @Test func filmsShowBothBellyEndingsAndAForeheadReward() {
        #expect(G.Route.menu == [.forehead,.keepRubbing,.lift])
        #expect(G.Route.keepRubbing.release > BellyTickleSession.requiredSeconds)
        #expect(G.Route.lift.release < BellyTickleSession.requiredSeconds)
        #expect(G.Route.forehead.release > HeadPettingSession.eggQualifyingSeconds)
        #expect(G.duration(.forehead) > G.Route.forehead.release + HeadEggVariant.backflip.visualDuration)
        #expect(G.duration(.lift) > G.Route.lift.release + 1.14)
        #expect(G.duration(.keepRubbing) > G.Route.keepRubbing.release + BellyTickleSession.duration)
        for route in G.Route.allCases {
            let times=G.stops(route)
            #expect(times.count==G.rows*G.columns)
            #expect(times.first==0 && times.last==G.duration(route))
            #expect(times.enumerated().allSatisfy {G.poster($0.element,route:route)==$0.offset})
            #expect(G.poster(-0.1,route:route)==0)
            #expect(G.poster(100,route:route)==7)
        }
    }

    @Test func modelMoviesHaveRetinaSizeSilentStepSheets() throws {
        for route in G.Route.allCases {
            let url=artwork.appendingPathComponent(route.resource+".mov")
            let data=try Data(contentsOf:url,options:.mappedIfSafe)
            #expect(data.count>80_000)
            #expect(data.count<5_000_000)
            let png=try Data(contentsOf:artwork.appendingPathComponent(route.posterResource+".png"))
            let image=try #require(NSBitmapImageRep(data:png))
            #expect(image.hasAlpha && image.pixelsWide==720*4 && image.pixelsHigh==432*2)
        }
    }

    @Test func bothFlavorsSupportPassiveStepThroughAndRewind() {
        _=NSApplication.shared
        for raw in [true,false] {
            let panel=PetInteractionGuide(raw:raw,reduceMotion:{true})
            panel.scene.artworkDirectory=artwork
            panel.loadViewIfNeeded()
            #expect(!panel.playing && panel.action.title=="下一步")
            for (index,route) in G.Route.menu.enumerated() {
                panel.routes.selectedSegment=index
                _=panel.routes.sendAction(panel.routes.action,to:panel.routes.target)
                #expect(panel.route==route)
                for _ in G.stops(route).dropFirst() {
                    _=panel.scene.sendAction(panel.scene.action,to:panel.scene.target)
                    #expect(!panel.playing && !panel.scene.hasPlayer)
                }
                #expect(panel.action.title=="回到开头")
                _=panel.action.sendAction(panel.action.action,to:panel.action.target)
                #expect(panel.action.title=="下一步")
            }
        }
    }

    @Test func missingFilmOffersKeyframesWithoutStartingAPlayer() {
        _=NSApplication.shared
        let panel=PetInteractionGuide(raw:false,reduceMotion:{false})
        panel.scene.artworkDirectory=nil
        panel.loadViewIfNeeded()
        panel.play()
        #expect(!panel.playing && !panel.scene.hasPlayer && panel.action.title=="下一步")
    }

    @Test func replaySwitchAndDismissTerminateThePreviousClock() async throws {
        _=NSApplication.shared
        let panel=PetInteractionGuide(raw:true,reduceMotion:{false})
        panel.scene.artworkDirectory=artwork
        panel.loadViewIfNeeded()
        panel.play();panel.play()
        #expect(panel.playing && panel.action.title=="重新播放" && panel.scene.hasPlayer)
        panel.routes.selectedSegment=1
        panel.changeRoute()
        #expect(!panel.playing && panel.action.title=="播放演示" && !panel.scene.hasPlayer)
        panel.play()
        panel.viewWillDisappear()
        try await Task.sleep(for:.milliseconds(85))
        #expect(!panel.playing && !panel.scene.hasPlayer)
    }
}
