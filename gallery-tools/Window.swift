
#if targetEnvironment(simulator)
import WebKit

// Capture the real simulator application's own window, excluding SpringBoard.
@MainActor
extension TonecraftBridgeViewController {
    func storeGallery() async {
        let output = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        func write(_ value:String,_ path:String) {
            try? value.write(to:output.appendingPathComponent(path),atomically:true,encoding:.utf8)
        }
        struct Missing: Error { var reason:String }
        func settle(_ ms:Int = 1000) async {
            try? await Task.sleep(nanoseconds:UInt64(ms) * 1_000_000)
        }
        await settle(1800)
        guard let web = self.webView, let window = view.window else { write("no window","failed");return }
        func action(_ expression:String) async throws {
            let script = "(()=>{const q=s=>document.querySelector(s),many=s=>[...document.querySelectorAll(s)],pick=(e,v)=>{if(!e)return false;e.value=v;e.dispatchEvent(new Event('change',{bubbles:true}));return true};return Boolean(" + expression + ")})()"
            for _ in 0..<60 {
                if let ok = try? await web.evaluateJavaScript(script) as? Bool, ok {return}
                await settle(300)
            }
            throw Missing(reason:expression)
        }
        var summary = ""
        func frame(_ name:String,_ target:String = "top",_ inset:Int = 0) async throws {
            try await action("(document.activeElement?.blur(),true)")
            if target == "top" {
                try await action("(window.scrollTo({top:0,behavior:'instant'}),true)")
            } else {
                try await action("q('\(target)') && (window.scrollTo({top:window.scrollY+q('\(target)').getBoundingClientRect().top-\(inset),behavior:'instant'}),true)")
            }
            await settle(1300)
            let format = UIGraphicsImageRendererFormat()
            format.opaque = true
            format.scale = window.screen.scale
            format.preferredRange = .standard
            let renderer = UIGraphicsImageRenderer(bounds:window.bounds,format:format)
            let data = renderer.pngData { _ in
                window.drawHierarchy(in:window.bounds,afterScreenUpdates:true)
            }
            try data.write(to:output.appendingPathComponent(name+".png"),options:.atomic)
            let details = try await web.evaluateJavaScript("JSON.stringify([document.documentElement.lang,scrollY,document.querySelector('.instrument-feature h3, .setup-summary strong, #score-heading')?.textContent,document.querySelector('#setup-title')?.textContent, document.querySelectorAll('.score-container svg').length])")
            summary += "\(name): \(details)\n"
            write(summary,"frames.txt")
            write(name,"current")
            await settle(850)
        }
        func next() async throws {
            try await action("!!q('.setup-actions button.primary-button:not(:disabled)') && (q('.setup-actions button.primary-button').click(),true)")
            await settle(1250)
        }
        do {
            try await action("!!q('.studio-cta')")
            try await action("document.documentElement.lang==='zh-TW'||pick(q('.language-switch select'),'zh-TW')")
            try await action("q('.studio-cta')?.textContent.includes('翻開今日練習')")
            await settle(2300)
            try await action("!!q('.studio-cta') && (q('.studio-cta').click(),true)")
            try await action("many('.instrument-card').some(e=>e.querySelector('strong')?.textContent==='小提琴'&&(e.click(),true))")
            try await action("q('.instrument-feature h3')?.textContent==='小提琴'")
            await settle(1800)
            let phone = window.bounds.width < 650
            if phone {
                try await frame("02-instruments",".setup-panel",77)
                try await frame("02-heading",".setup-panel",26)
                try await frame("02-gallery",".instrument-feature",16)
                try await frame("02-steps",".steps",72)
            } else {
                try await frame("02-instruments")
            }
            try await action("many('.family-tabs button').some(e=>e.textContent==='弦樂'&&(e.click(),true))")
            await settle(600)
            if phone {
                try await frame("02-strings",".setup-panel",77)
                try await frame("02-selected",".steps",72)
            } else {try await frame("02-strings")}
            try await next()
            try await action("!!q('.staff-range-picker')")
            try await action("pick(many('.setup-content details select').at(-1),'81')")
            await settle(750)
            try await frame("03-range",phone ? ".setup-panel" : "top",14)
            if phone {try await frame("03-pitches",".staff-range-picker",14)}
            try await next()
            try await action("!!q('.difficulty-card')")
            try await frame("04-difficulty",phone ? ".setup-panel" : "top",14)
            try await action("many('.difficulty-card').length===3 && (many('.difficulty-card')[1].click(),true)")
            try await action("pick(q('.two-fields select'),'Moderate')")
            await settle(850)
            try await frame("04-intermediate",phone ? ".setup-panel" : "top",77)
            if phone {try await frame("04-steps",".steps",72)}
            try await next()
            try await action("!!q('.advanced-options')")
            try await frame("05-meter",phone ? ".setup-panel" : "top",77)
            if phone {try await frame("05-steps",".steps",72)}
            try await next()
            try await action("q('#score-heading')?.textContent.includes('小提琴')&&!!q('.score-container svg')")
            await settle(2300)
            try await frame("01-practice",phone ? ".score-card" : "top",84)
            try await frame("01-controls",".practice-toolbar",12)
            if phone {
                try await frame("01-music",".score-top",64)
                try await action("!!q('.score-focus-controls input') && (Object.getOwnPropertyDescriptor(HTMLInputElement.prototype,'value').set.call(q('.score-focus-controls input'),'0.8'),q('.score-focus-controls input').dispatchEvent(new Event('input',{bubbles:true})),true)")
                await settle(1450)
                try await frame("01-compact",".score-card",83)
                try await frame("01-staff",".score-card",112)
            }
            if (try? await web.evaluateJavaScript("!!document.querySelector('.score-focus-button')") as? Bool) == true {
                try await action("(q('.score-focus-button').click(),true)")
                await settle(1200)
                try await frame("01-focus")
            }
            write("OK","done")
        } catch {
            let details = try? await web.evaluateJavaScript("document.body.innerText.slice(0,1000)")
            write("\(error)\n\(String(describing:details))","failed")
        }
    }
}
#endif

