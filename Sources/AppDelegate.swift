import UIKit
import WebKit

@main
class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    func application(_ a: UIApplication, didFinishLaunchingWithOptions o: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        window = UIWindow(frame: UIScreen.main.bounds)
        window?.rootViewController = WebVC()
        window?.makeKeyAndVisible()
        return true
    }
}

class WebVC: UIViewController, WKUIDelegate, WKNavigationDelegate {
    var web: WKWebView!
    override var prefersStatusBarHidden: Bool { true }

    override func viewDidLoad() {
        super.viewDidLoad()
        if #available(iOS 13.0, *) { view.backgroundColor = .systemBackground } else { view.backgroundColor = .white }
        let c = WKWebViewConfiguration()
        c.allowsInlineMediaPlayback = true
        c.mediaTypesRequiringUserActionForPlayback = []

        c.userContentController.add(self, name: "folder")
        c.userContentController.addUserScript(WKUserScript(source: #"window.IPAFolder={_i:0,_c:{},_call:function(a,p){return new Promise(function(r){var i=++IPAFolder._i;IPAFolder._c[i]=r;p=p||{};p.id=i;p.action=a;webkit.messageHandlers.folder.postMessage(p)})},_done:function(i,v){IPAFolder._c[i](v);delete IPAFolder._c[i]},pick:function(){return this._call('pick')},list:function(){return this._call('list')},read:function(n,b){return this._call('read',{name:n,b64:!!b})},write:function(n,t){return this._call('write',{name:n,text:t})},writeBase64:function(n,d){return this._call('write',{name:n,text:'',b64:d})}};"#, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        c.userContentController.add(NativeBridge.shared, name: "native")
        c.userContentController.addUserScript(WKUserScript(source: #"window.IPA={_i:0,_c:{},_call:function(a,p){return new Promise(function(r){var i=++IPA._i;IPA._c[i]=r;p=p||{};p.id=i;p.action=a;webkit.messageHandlers.native.postMessage(p)})},_done:function(i,v){IPA._c[i](v);delete IPA._c[i]},haptic:function(t){return this._call('haptic',{type:t||'medium'})},vibrate:function(){return this._call('vibrate')},torch:function(on){return this._call('torch',{on:on!==false})},share:function(t,u){return this._call('share',{text:t||'',url:u||''})},copy:function(t){return this._call('copy',{text:t})},paste:function(){return this._call('paste')},brightness:function(v){return this._call('brightness',{value:v})},device:function(){return this._call('device')},notify:function(t,b,s){return this._call('notify',{title:t,body:b||'',sec:s||1})},speak:function(t,l){return this._call('speak',{text:t,lang:l||'pl-PL'})},stopSpeak:function(){return this._call('stopSpeak')},settings:function(){return this._call('settings')},awake:function(on){return this._call('awake',{on:on!==false})}};navigator.vibrate=function(p){var d=Array.isArray(p)?p[0]:p;IPA.haptic(d<=30?'light':d<=100?'medium':'heavy');return true};"#, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        c.preferences.setValue(true, forKey: "allowFileAccessFromFileURLs")
        web = WKWebView(frame: view.bounds, configuration: c)
        web.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        web.uiDelegate = self; web.navigationDelegate = self
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.isOpaque = false
        web.backgroundColor = .clear
        web.scrollView.backgroundColor = .clear
        NativeBridge.shared.web = web
        NativeBridge.shared.vc = self
        view.addSubview(web)
        if let u = Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "www") {
            web.loadFileURL(u, allowingReadAccessTo: u.deletingLastPathComponent())
        }
    }
    @available(iOS 15.0, *)
    func webView(_ w: WKWebView, requestMediaCapturePermissionFor o: WKSecurityOrigin, initiatedByFrame f: WKFrameInfo, type: WKMediaCaptureType, decisionHandler: @escaping (WKPermissionDecision) -> Void) { decisionHandler(.grant) }
    func webView(_ w: WKWebView, runJavaScriptAlertPanelWithMessage m: String, initiatedByFrame f: WKFrameInfo, completionHandler: @escaping () -> Void) {
        let a = UIAlertController(title: nil, message: m, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler() })
        present(a, animated: true)
    }
    func webView(_ w: WKWebView, decidePolicyFor n: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if let u = n.request.url, ["tel","mailto","sms"].contains(u.scheme ?? "") { UIApplication.shared.open(u); decisionHandler(.cancel); return }
        if n.navigationType == .linkActivated, let u = n.request.url, ["http","https"].contains(u.scheme ?? "") { UIApplication.shared.open(u); decisionHandler(.cancel); return }
        decisionHandler(.allow)
    }
}

let FOLDER_READ = true
let FOLDER_WRITE = true
var folderPending: ((URL?) -> Void)?

extension WebVC: WKScriptMessageHandler, UIDocumentPickerDelegate {
    func userContentController(_ u: WKUserContentController, didReceive m: WKScriptMessage) {
        guard let b = m.body as? [String: Any], let id = b["id"] as? Int, let a = b["action"] as? String else { return }
        func reply(_ o: [String: Any]) {
            if let d = try? JSONSerialization.data(withJSONObject: o), let s = String(data: d, encoding: .utf8) {
                web.evaluateJavaScript("IPAFolder._done(\(id), \(s))")
            }
        }
        if a == "pick" {
            let p = UIDocumentPickerViewController(documentTypes: ["public.folder"], in: .open)
            p.delegate = self
            folderPending = { url in
                if let url = url, url.startAccessingSecurityScopedResource() {
                    defer { url.stopAccessingSecurityScopedResource() }
                    if let bm = try? url.bookmarkData() { UserDefaults.standard.set(bm, forKey: "folderBM") }
                    reply(["ok": true, "name": url.lastPathComponent])
                } else {
                    reply(["ok": false, "error": "Nie wybrano folderu"])
                }
            }
            present(p, animated: true)
            return
        }
        guard let bm = UserDefaults.standard.data(forKey: "folderBM") else {
            reply(["ok": false, "error": "Najpierw wybierz folder: IPAFolder.pick()"]); return
        }
        var stale = false
        guard let dir = try? URL(resolvingBookmarkData: bm, bookmarkDataIsStale: &stale), dir.startAccessingSecurityScopedResource() else {
            reply(["ok": false, "error": "Brak dostępu do folderu — wybierz go ponownie"]); return
        }
        defer { dir.stopAccessingSecurityScopedResource() }
        let name = ((b["name"] as? String) ?? "").replacingOccurrences(of: "/", with: "_")
        let url = dir.appendingPathComponent(name)
        do {
            switch a {
            case "list":
                guard FOLDER_READ else { reply(["ok": false, "error": "Odczyt z folderu jest wyłączony"]); return }
                reply(["ok": true, "data": try FileManager.default.contentsOfDirectory(atPath: dir.path)])
            case "read":
                guard FOLDER_READ else { reply(["ok": false, "error": "Odczyt z folderu jest wyłączony"]); return }
                let d = try Data(contentsOf: url)
                let asB64 = (b["b64"] as? Bool) ?? false
                reply(["ok": true, "data": asB64 ? d.base64EncodedString() : (String(data: d, encoding: .utf8) ?? "")])
            case "write":
                guard FOLDER_WRITE else { reply(["ok": false, "error": "Zapis do folderu jest wyłączony"]); return }
                if let t = b["b64"] as? String, let d = Data(base64Encoded: t) {
                    try d.write(to: url)
                } else {
                    try ((b["text"] as? String) ?? "").write(to: url, atomically: true, encoding: .utf8)
                }
                reply(["ok": true])
            default:
                reply(["ok": false, "error": "Nieznana akcja"])
            }
        } catch {
            reply(["ok": false, "error": error.localizedDescription])
        }
    }
    func documentPicker(_ c: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) { folderPending?(urls.first); folderPending = nil }
    func documentPickerWasCancelled(_ c: UIDocumentPickerViewController) { folderPending?(nil); folderPending = nil }
}

import AVFoundation
import AudioToolbox
import UserNotifications

final class NativeBridge: NSObject, WKScriptMessageHandler {
    static let shared = NativeBridge()
    weak var web: WKWebView?
    weak var vc: UIViewController?
    let speech = AVSpeechSynthesizer()
    let allow: Set<String> = ["sys"]
    let groups: [String: String] = ["haptic": "haptic", "vibrate": "haptic", "torch": "torch", "share": "share", "copy": "clip", "paste": "clip", "brightness": "bright", "device": "dev", "notify": "notif", "speak": "speech", "stopSpeak": "speech", "settings": "sys", "awake": "sys"]

    func userContentController(_ u: WKUserContentController, didReceive m: WKScriptMessage) {
        guard let b = m.body as? [String: Any], let id = b["id"] as? Int, let a = b["action"] as? String else { return }
        func reply(_ o: [String: Any]) {
            if let d = try? JSONSerialization.data(withJSONObject: o), let s = String(data: d, encoding: .utf8) {
                web?.evaluateJavaScript("IPA._done(\(id), \(s))")
            }
        }
        guard let g = groups[a], allow.contains(g) else {
            reply(["ok": false, "error": "Funkcja \(a) jest wyłączona"]); return
        }
        switch a {
        case "haptic":
            switch (b["type"] as? String) ?? "medium" {
            case "light": UIImpactFeedbackGenerator(style: .light).impactOccurred()
            case "heavy": UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
            case "success": UINotificationFeedbackGenerator().notificationOccurred(.success)
            case "warning": UINotificationFeedbackGenerator().notificationOccurred(.warning)
            case "error": UINotificationFeedbackGenerator().notificationOccurred(.error)
            case "selection": UISelectionFeedbackGenerator().selectionChanged()
            default: UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            }
            reply(["ok": true])
        case "vibrate":
            AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
            reply(["ok": true])
        case "torch":
            guard let d = AVCaptureDevice.default(for: .video), d.hasTorch else {
                reply(["ok": false, "error": "Brak latarki w tym urządzeniu"]); return
            }
            do {
                try d.lockForConfiguration()
                d.torchMode = ((b["on"] as? Bool) ?? true) ? .on : .off
                d.unlockForConfiguration()
                reply(["ok": true])
            } catch { reply(["ok": false, "error": error.localizedDescription]) }
        case "share":
            var items: [Any] = []
            if let t = b["text"] as? String, !t.isEmpty { items.append(t) }
            if let s = b["url"] as? String, let u = URL(string: s) { items.append(u) }
            guard !items.isEmpty, let v = vc else { reply(["ok": false, "error": "Brak treści do udostępnienia"]); return }
            let p = UIActivityViewController(activityItems: items, applicationActivities: nil)
            p.popoverPresentationController?.sourceView = v.view
            p.popoverPresentationController?.sourceRect = CGRect(x: v.view.bounds.midX, y: v.view.bounds.midY, width: 0, height: 0)
            v.present(p, animated: true)
            reply(["ok": true])
        case "copy":
            UIPasteboard.general.string = (b["text"] as? String) ?? ""
            reply(["ok": true])
        case "paste":
            reply(["ok": true, "data": UIPasteboard.general.string ?? ""])
        case "brightness":
            #if targetEnvironment(macCatalyst)
            reply(["ok": false, "error": "Niedostępne na Macu"])
            #else
            if let v = b["value"] as? Double { UIScreen.main.brightness = CGFloat(max(0, min(1, v))) }
            reply(["ok": true, "data": Double(UIScreen.main.brightness)])
            #endif
        case "device":
            let d = UIDevice.current
            d.isBatteryMonitoringEnabled = true
            let info: [String: Any] = ["system": d.systemName, "version": d.systemVersion, "model": d.model, "battery": Double(d.batteryLevel), "charging": d.batteryState == .charging || d.batteryState == .full, "lowPower": ProcessInfo.processInfo.isLowPowerModeEnabled, "locale": Locale.current.identifier]
            reply(["ok": true, "data": info])
        case "notify":
            let c = UNUserNotificationCenter.current()
            c.requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
                DispatchQueue.main.async {
                    guard granted else { reply(["ok": false, "error": "Brak zgody na powiadomienia"]); return }
                    let n = UNMutableNotificationContent()
                    n.title = (b["title"] as? String) ?? ""
                    n.body = (b["body"] as? String) ?? ""
                    n.sound = .default
                    let sec = max(1, (b["sec"] as? Double) ?? 1)
                    c.add(UNNotificationRequest(identifier: UUID().uuidString, content: n, trigger: UNTimeIntervalNotificationTrigger(timeInterval: sec, repeats: false)))
                    reply(["ok": true])
                }
            }
        case "speak":
            let u = AVSpeechUtterance(string: (b["text"] as? String) ?? "")
            u.voice = AVSpeechSynthesisVoice(language: (b["lang"] as? String) ?? "pl-PL")
            speech.speak(u)
            reply(["ok": true])
        case "stopSpeak":
            speech.stopSpeaking(at: .immediate)
            reply(["ok": true])
        case "settings":
            if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) }
            reply(["ok": true])
        case "awake":
            UIApplication.shared.isIdleTimerDisabled = (b["on"] as? Bool) ?? true
            reply(["ok": true])
        default:
            reply(["ok": false, "error": "Nieznana akcja"])
        }
    }
}
