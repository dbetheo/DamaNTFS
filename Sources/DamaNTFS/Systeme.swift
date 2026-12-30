import Foundation

enum Systeme {
    static func identifiantSain(_ id: String) -> Bool {
        guard !id.isEmpty, id.count < 32 else { return false }
        let ok = Set("abcdefghijklmnopqrstuvwxyz0123456789")
        guard id.unicodeScalars.allSatisfy({ ok.contains(Character($0)) }) else { return false }
        return id.hasPrefix("disk") && id.contains("s")
    }

    static func binaireNtfsmac() -> String? {
        let candidats = [
            "/opt/homebrew/bin/ntfsmac",
            "/usr/local/bin/ntfsmac"
        ]
        if let trouve = candidats.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) {
            return trouve
        }
        let which = lancer("/usr/bin/which", ["ntfsmac"])
        let chemin = String(decoding: which.sortie, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if which.code == 0, chemin.hasPrefix("/"), FileManager.default.isExecutableFile(atPath: chemin) {
            return chemin
        }
        return nil
    }

    static func pointDeMontage(id: String) -> String {
        "/Volumes/NTFS_\(id)"
    }

    static func lancer(_ outil: String, _ args: [String]) -> (code: Int32, sortie: Data) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: outil)
        p.arguments = args
        let tube = Pipe()
        p.standardOutput = tube
        p.standardError = tube
        p.standardInput = FileHandle.nullDevice
        do { try p.run() } catch { return (127, Data(error.localizedDescription.utf8)) }
        let data = tube.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus, data)
    }

    static func montagesNFS() -> [String: (String, Bool)] {
        let texte = String(decoding: lancer("/sbin/mount", []).sortie, as: UTF8.self)
        var resultat: [String: (String, Bool)] = [:]
        for brut in texte.split(separator: "\n") {
            let ligne = String(brut)
            guard let onRange = ligne.range(of: " on ") else { continue }
            let source = String(ligne[..<onRange.lowerBound])
            let reste = String(ligne[onRange.upperBound...])
            guard let paren = reste.lastIndex(of: "(") else { continue }
            let point = reste[..<paren].trimmingCharacters(in: .whitespaces)
            let options = reste[paren...]
            guard options.contains("nfs") else { continue }
            let id = identifiantDepuisSourceNFS(source)
            guard !id.isEmpty else { continue }
            resultat[id] = (point, options.contains("read-only") || options.contains("ro,"))
        }
        return resultat
    }

    static func identifiantDepuisSourceNFS(_ source: String) -> String {
        let hote = source.split(separator: ":").first.map(String.init) ?? source
        let sansLocal = hote.hasSuffix(".local") ? String(hote.dropLast(6)) : hote
        return identifiantSain(sansLocal) ? sansLocal : ""
    }

    static func monter(_ id: String) -> (ok: Bool, journal: String) {
        guard identifiantSain(id), let binaire = binaireNtfsmac() else {
            return (false, "ntfsmac introuvable. Installe-le : brew install ntfsmac")
        }
        let point = pointDeMontage(id: id)
        let corps = """
        set +e
        echo "== démontage du volume macOS (lecture seule) =="
        /usr/sbin/diskutil unmount /dev/\(id)
        echo "== création du point de montage =="
        /bin/mkdir -p \(q(point))
        if [ ! -d \(q(point)) ]; then
          echo "Impossible de créer \(point)"
          echo "RC=1"
          exit 0
        fi
        echo "== ntfsmac mount \(id) \(point) =="
        \(q(binaire)) mount \(id) \(q(point))
        RC=$?
        echo "RC=$RC"
        exit 0
        """
        return admin(corps)
    }

    static func demonter(_ id: String, point: String) -> (ok: Bool, journal: String) {
        guard identifiantSain(id), let binaire = binaireNtfsmac() else {
            return (false, "ntfsmac introuvable")
        }
        guard point.hasPrefix("/Volumes/"), !point.contains("'"), !point.contains("\n") else {
            return (false, "Point de montage refusé")
        }
        let disque = disqueEntier(id)
        let corps = """
        set +e
        echo "== ntfsmac unmount =="
        \(q(binaire)) unmount \(q(point))
        echo "== éjection \(disque) =="
        /usr/sbin/diskutil eject \(disque)
        RC=$?
        echo "RC=$RC"
        exit 0
        """
        return admin(corps)
    }

    static func disqueEntier(_ id: String) -> String {
        guard let s = id.lastIndex(of: "s"), s > id.startIndex else { return id }
        return String(id[..<s])
    }

    /// Vrai sudo dans Terminal. do shell script est root, mais pas une session sudo :
    /// ntfsmac répond Insufficient permissions et PREMOUNT_BRIDGE_UNOBSERVED.
    static func admin(_ corps: String) -> (ok: Bool, journal: String) {
        let id = UUID().uuidString
        let inner = "/tmp/damantfs-\(id)-root.sh"
        let lanceur = "/tmp/damantfs-\(id).sh"
        let journal = "/tmp/damantfs-\(id).log"
        let scriptRoot = """
        #!/bin/bash
        set +e
        \(corps)
        """
        let scriptLanceur = """
        #!/bin/bash
        echo "DamaNTFS : entre le mot de passe du Mac." > /dev/tty
        sudo -k
        sudo /bin/bash \(q(inner)) > \(q(journal)) 2>&1
        echo "SUDO_RC=$?" >> \(q(journal))
        echo "Terminé. Tu peux fermer cette fenêtre." > /dev/tty
        """
        do {
            try scriptRoot.write(to: URL(fileURLWithPath: inner), atomically: true, encoding: .utf8)
            try scriptLanceur.write(to: URL(fileURLWithPath: lanceur), atomically: true, encoding: .utf8)
        } catch {
            return (false, error.localizedDescription)
        }
        let apple = """
        tell application "Terminal"
            activate
            do script "/bin/bash \(lanceur)"
        end tell
        """
        let depart = lancer("/usr/bin/osascript", ["-e", apple])
        if depart.code != 0 {
            let erreur = String(decoding: depart.sortie, as: UTF8.self)
            return (false, "Impossible d'ouvrir Terminal. Autorise DamaNTFS à contrôler Terminal (Réglages, Confidentialité, Automatisation).\n\(erreur)")
        }
        let debut = Date()
        var texte = ""
        while Date().timeIntervalSince(debut) < 180 {
            if let data = FileManager.default.contents(atPath: journal) {
                texte = String(decoding: data, as: UTF8.self)
                if texte.contains("SUDO_RC=") { break }
            }
            Thread.sleep(forTimeInterval: 0.4)
        }
        try? FileManager.default.removeItem(atPath: inner)
        try? FileManager.default.removeItem(atPath: lanceur)
        if texte.isEmpty {
            return (false, "Terminal ouvert, mais aucune sortie après 3 minutes. Mot de passe annulé ?")
        }
        let ok = texte.contains("RC=0") || texte.contains(" mounted")
        return (ok, texte)
    }

    static func q(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }

    static func testEcriture(_ dossier: String) -> Bool {
        let url = URL(fileURLWithPath: dossier).appendingPathComponent(".damantfs-test-\(UUID().uuidString)")
        let contenu = Data("test".utf8)
        do {
            try contenu.write(to: url, options: .withoutOverwriting)
            let relu = try Data(contentsOf: url)
            try FileManager.default.removeItem(at: url)
            return relu == contenu
        } catch {
            return false
        }
    }

    static func plist(_ outil: String, _ args: [String]) -> [String: Any]? {
        let r = lancer(outil, args)
        guard r.code == 0,
              let objet = try? PropertyListSerialization.propertyList(from: r.sortie, options: [], format: nil),
              let dict = objet as? [String: Any] else { return nil }
        return dict
    }
}
