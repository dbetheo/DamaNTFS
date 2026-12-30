import SwiftUI
import AppKit

struct ExternalVolume: Identifiable, Hashable {
    let id: String
    let name: String
    let size: String
    let isReadOnly: Bool
    let mountPoint: String
    var actif: Bool { mountPoint != "Non monté" && !isReadOnly }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }
}

@MainActor
final class DriveManager: ObservableObject {
    @Published var drives: [ExternalVolume] = []
    @Published var selectedID: String?
    @Published var status = "Recherche des disques externes…"
    @Published var output = ""
    @Published var busy = false
    @Published var enginePath: String? = Systeme.binaireNtfsmac()

    private var timer: Timer?

    init() {
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 4, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    func refresh() {
        guard !busy else { return }
        enginePath = Systeme.binaireNtfsmac()
        let liste = Systeme.plist("/usr/sbin/diskutil", ["list", "-plist", "external", "physical"])
        var ids: [String] = []
        if let disques = liste?["AllDisksAndPartitions"] as? [[String: Any]] {
            for disque in disques {
                let partitions = (disque["Partitions"] as? [[String: Any]]) ?? []
                for part in partitions {
                    let contenu = (part["Content"] as? String) ?? ""
                    guard contenu.localizedCaseInsensitiveContains("ntfs"),
                          let id = part["DeviceIdentifier"] as? String,
                          Systeme.identifiantSain(id) else { continue }
                    ids.append(id)
                }
            }
        }
        if ids.isEmpty {
            ids = identifiantsTexte()
        }

        let nfs = Systeme.montagesNFS()
        var found: [ExternalVolume] = []
        for id in ids {
            let info = Systeme.plist("/usr/sbin/diskutil", ["info", "-plist", "/dev/\(id)"]) ?? [:]
            let nom = (info["VolumeName"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? id
            let taille = tailleLisible(entier(info["TotalSize"] ?? info["Size"]))
            if let montage = nfs[id] {
                found.append(ExternalVolume(id: id, name: nom, size: taille, isReadOnly: montage.1, mountPoint: montage.0))
            } else if let point = info["MountPoint"] as? String, !point.isEmpty {
                found.append(ExternalVolume(id: id, name: nom, size: taille, isReadOnly: true, mountPoint: point + " (macOS, lecture seule)"))
            } else {
                found.append(ExternalVolume(id: id, name: nom, size: taille, isReadOnly: true, mountPoint: "Non monté"))
            }
        }
        let listeChangee = found.map(\.id) != drives.map(\.id)
        drives = found
        if selectedID == nil || !found.contains(where: { $0.id == selectedID }) {
            selectedID = found.first?.id
        }
        if listeChangee || found.isEmpty {
            status = found.isEmpty ? "Aucun volume NTFS externe détecté" : "\(found.count) volume(s) NTFS détecté(s)"
        }
    }

    func mountSelected() {
        guard !busy, let drive = drives.first(where: { $0.id == selectedID }) else {
            status = "Sélectionne un disque"
            return
        }
        guard Systeme.identifiantSain(drive.id) else { status = "Identifiant disque refusé"; return }
        guard Systeme.montagesNFS()[drive.id] == nil else { status = "Ce disque est déjà activé"; return }
        guard enginePath != nil else { status = "Moteur ntfsmac non installé"; return }
        busy = true
        status = "Activation en cours. macOS va demander le mot de passe. La première fois peut prendre une minute."
        let id = drive.id
        let nom = drive.name
        Task.detached {
            let resultat = Systeme.monter(id)
            let nfs = Systeme.montagesNFS()[id]
            var message = "Échec du montage"
            var ouvrir: String?
            if let nfs {
                if nfs.1 {
                    message = "Monté en lecture seule seulement"
                } else if Systeme.testEcriture(nfs.0) {
                    message = "\(nom) : lecture et écriture vérifiées"
                    ouvrir = nfs.0
                } else {
                    message = "Monté sur \(nfs.0), mais le test d'écriture a échoué"
                    ouvrir = nfs.0
                }
            } else if resultat.journal.contains(" mounted") || resultat.journal.contains("RC=0") {
                message = "ntfsmac annonce un montage, mais le volume n'est pas dans la table mount"
            }
            await MainActor.run {
                self.busy = false
                self.output = resultat.journal
                self.refresh()
                self.status = message
                if let ouvrir {
                    NSWorkspace.shared.open(URL(fileURLWithPath: ouvrir))
                }
            }
        }
    }

    func unmountSelected() {
        guard !busy, let drive = drives.first(where: { $0.id == selectedID }) else {
            status = "Sélectionne un disque"
            return
        }
        guard Systeme.identifiantSain(drive.id) else { status = "Identifiant disque refusé"; return }
        busy = true
        status = "Éjection en cours…"
        let id = drive.id
        Task.detached {
            var journal = ""
            if let m = Systeme.montagesNFS()[id] {
                let r = Systeme.demonter(id, point: m.0)
                journal = r.journal
            } else {
                let entier = Systeme.disqueEntier(id)
                let e = Systeme.lancer("/usr/sbin/diskutil", ["eject", entier])
                journal = String(decoding: e.sortie, as: UTF8.self)
            }
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            let encore = Systeme.montagesNFS()[id] != nil
            await MainActor.run {
                self.busy = false
                self.output = journal
                self.refresh()
                self.status = encore ? "Démontage refusé : ne débranche pas" : "Disque éjecté, tu peux le débrancher"
            }
        }
    }

    func diagnose() {
        guard let path = enginePath ?? Systeme.binaireNtfsmac() else {
            status = "Moteur ntfsmac non installé"
            output = "brew install ntfsmac"
            return
        }
        busy = true
        status = "Diagnostic…"
        Task.detached {
            let r = Systeme.lancer(path, ["diagnose"])
            let texte = String(decoding: r.sortie, as: UTF8.self)
            await MainActor.run {
                self.busy = false
                self.output = texte
                self.status = "Diagnostic terminé"
                self.refresh()
            }
        }
    }

    private func identifiantsTexte() -> [String] {
        let result = Systeme.lancer("/usr/sbin/diskutil", ["list", "external", "physical"])
        guard result.code == 0 else { return [] }
        var ids: [String] = []
        for row in String(decoding: result.sortie, as: UTF8.self).components(separatedBy: .newlines)
        where row.localizedCaseInsensitiveContains("windows_ntfs") || row.localizedCaseInsensitiveContains("ntfs") {
            let fields = row.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            if let identifier = fields.last, Systeme.identifiantSain(identifier) {
                ids.append(identifier)
            }
        }
        return ids
    }

    private func entier(_ valeur: Any?) -> Int64 {
        guard let valeur, let n = valeur as? NSNumber else { return 0 }
        return n.int64Value
    }

    private func tailleLisible(_ octets: Int64) -> String {
        guard octets > 0 else { return "Taille inconnue" }
        let go = Double(octets) / 1_000_000_000
        return String(format: "%.1f Go", go)
    }
}

@main
struct DamaNTFSApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var manager = DriveManager()

    var body: some Scene {
        WindowGroup {
            DamaPanel()
                .environmentObject(manager)
                .frame(minWidth: 520, minHeight: 580)
        }
        .defaultSize(width: 540, height: 640)
        .windowResizability(.contentMinSize)
    }
}

struct DamaPanel: View {
    @EnvironmentObject private var manager: DriveManager

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "externaldrive.badge.checkmark")
                    .font(.system(size: 28))
                VStack(alignment: .leading, spacing: 2) {
                    Text("DamaNTFS").font(.title2.bold())
                    Text("NTFS en écriture, via ntfsmac").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Circle()
                    .fill(manager.drives.contains(where: \.actif) ? .green : .gray)
                    .frame(width: 9, height: 9)
            }

            GroupBox {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(manager.status).font(.subheadline.weight(.semibold))
                        Text(manager.enginePath ?? "Moteur ntfsmac manquant : brew install ntfsmac")
                            .font(.caption).foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    Button { manager.refresh() } label: { Image(systemName: "arrow.clockwise") }
                        .disabled(manager.busy)
                }
                .padding(4)
            }

            if manager.drives.isEmpty {
                ContentUnavailableView(
                    "Aucun disque NTFS",
                    systemImage: "externaldrive",
                    description: Text("Branche le disque. S'il est déjà monté par macOS en lecture seule, il apparaîtra ici.")
                )
                .frame(maxWidth: .infinity, minHeight: 120)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    Text("DISQUES").font(.caption.bold()).foregroundStyle(.secondary)
                    ForEach(manager.drives) { drive in
                        Button { manager.selectedID = drive.id } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "externaldrive.fill").font(.title3)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(drive.name).font(.body.weight(.semibold))
                                    Text("\(drive.id) · \(drive.size)").font(.caption).foregroundStyle(.secondary)
                                    Text(drive.mountPoint).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                                }
                                Spacer()
                                Text(drive.actif ? "Écriture" : "Lecture seule")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(drive.actif ? .green : .orange)
                                if manager.selectedID == drive.id {
                                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.blue)
                                }
                            }
                            .padding(10)
                            .background(manager.selectedID == drive.id ? Color.accentColor.opacity(0.12) : Color.secondary.opacity(0.08))
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            HStack(spacing: 8) {
                Button { manager.mountSelected() } label: {
                    Label("Activer l'écriture", systemImage: "pencil")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(manager.busy || manager.selectedID == nil || manager.enginePath == nil)

                Button { manager.unmountSelected() } label: {
                    Label("Éjecter", systemImage: "eject")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(manager.busy || manager.selectedID == nil)
            }

            HStack {
                Button("Diagnostic") { manager.diagnose() }.disabled(manager.busy)
                Spacer()
                if manager.busy { ProgressView().controlSize(.small) }
            }

            GroupBox("Journal") {
                ScrollView {
                    Text(manager.output.isEmpty ? "En attente. Le mot de passe est demandé par macOS, comme sudo." : manager.output)
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(height: 140)
            }

            Text("Même commande que celle qui a marché dans le Terminal : diskutil unmount, mkdir -p /Volumes/NTFS_disk…, ntfsmac mount. Ne débranche pas pendant une copie.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .onAppear { manager.refresh() }
    }
}
