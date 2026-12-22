import UIKit
import WebKit
import UniformTypeIdentifiers

@main
class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        window = UIWindow(frame: UIScreen.main.bounds)
        window?.rootViewController = WebVC()
        window?.makeKeyAndVisible()
        return true
    }
}

class WebVC: UIViewController, WKScriptMessageHandler, UIDocumentPickerDelegate {
    var modo = "open"
    var web: WKWebView!
    var buffer = Data()

    override func loadView() {
        let config = WKWebViewConfiguration()
        config.userContentController.add(self, name: "guardar")
        config.userContentController.add(self, name: "abrir")
        web = WKWebView(frame: .zero, configuration: config)
        web.isOpaque = false
        web.backgroundColor = UIColor(red: 0.05, green: 0.05, blue: 0.1, alpha: 1)
        web.scrollView.bounces = false
        web.scrollView.alwaysBounceVertical = false
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.scrollView.pinchGestureRecognizer?.isEnabled = false
        view = web
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        if let url = Bundle.main.url(forResource: "index", withExtension: "html") {
            web.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        }
    }

    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .all }

    // Recibe el archivo guardado desde el HTML, por partes, y abre "Guardar en Archivos"
    func userContentController(_ ucc: WKUserContentController, didReceive message: WKScriptMessage) {
        if message.name == "abrir" {
            modo = ((message.body as? [String: Any])?["modo"] as? String) ?? "open"
            let picker = UIDocumentPickerViewController(forOpeningContentTypes: [UTType.item], asCopy: true)
            picker.allowsMultipleSelection = (modo == "imp")
            picker.delegate = self
            present(picker, animated: true)
            return
        }
        guard let d = message.body as? [String: Any],
              let name = d["name"] as? String, let b64 = d["chunk"] as? String,
              let i = d["i"] as? Int, let last = d["last"] as? Bool,
              let part = Data(base64Encoded: b64) else { return }
        if i == 0 { buffer = Data() }
        buffer.append(part)
        guard last else { return }
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let url = docs.appendingPathComponent((name as NSString).lastPathComponent)
        try? buffer.write(to: url)
        buffer = Data()
        let share = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        share.popoverPresentationController?.sourceView = view
        share.popoverPresentationController?.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
        present(share, animated: true)
    }

    // Archivos elegidos en el selector nativo: se pasan al HTML por partes
    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        var pasos: [() -> String] = []
        let size = 1_048_576
        for (k, url) in urls.enumerated() {
            guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { continue }
            let nombre = url.lastPathComponent.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "'", with: "\\'")
            pasos.append { "__ini(\(k),'\(nombre)')" }
            var o = 0
            repeat {
                let ini = o
                pasos.append { "__parte(\(k),'\(data.subdata(in: ini..<min(ini + size, data.count)).base64EncodedString())')" }
                o += size
            } while o < data.count
        }
        let ks = (0..<urls.count).map(String.init).joined(separator: ",")
        let m = modo
        pasos.append { "__listo('\(m)',[\(ks)])" }
        ejecutar(pasos, 0)
    }

    func ejecutar(_ pasos: [() -> String], _ i: Int) {
        guard i < pasos.count else { return }
        web.evaluateJavaScript(pasos[i]()) { _, _ in self.ejecutar(pasos, i + 1) }
    }
}
