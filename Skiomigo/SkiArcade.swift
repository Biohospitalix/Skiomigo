import SwiftUI

/// Tableau des dix meilleurs, comme sur une borne. Rien ne part sans validation.
struct SkiArcade: View {
    let run: String
    let title: String
    let event: SkiEvent
    let length: Int
    let jumps: Bool
    let style: SkiStyle
    let score: Int?

    private struct Row: Decodable { let nickname, style: String; let value: Int }
    private struct Reply: Decodable { let scores: [Row]?; let rank: Int?; let error: String? }
    private struct Entry: Encodable { let run, board, nickname, style: String; let value, length: Int }
    private enum Phase: Equatable { case loading, offline, ready, sending }

    private static var endpoint: URL {
        #if DEBUG
        if let text = UserDefaults.standard.string(forKey: "scoresURL"), let url = URL(string: text) { return url }
        #endif
        return URL(string: "https://kilomigo.com/skiomigo/scores")!
    }
    private static let limit = 12

    /// Majuscules sans accent, chiffres, espace et tiret, comme sur une borne.
    static func clean(_ text: String) -> String {
        let plain = text.folding(options:[.diacriticInsensitive,.widthInsensitive],locale:nil).uppercased()
        return String(plain.filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == " " || $0 == "-") }
            .drop { $0 == " " || $0 == "-" }.prefix(limit))
    }

    @Environment(\.dismiss) private var dismiss
    @AppStorage("game.nickname") private var saved = ""
    @State private var phase = Phase.loading
    @State private var rows = [Row]()
    @State private var rank: Int?
    @State private var refused = false
    @State private var nickname = ""
    private var final: String { nickname.trimmingCharacters(in:CharacterSet(charactersIn:" -")) }

    private let amber = Color(red:1,green:0.8,blue:0.1), cyan = Color(red:0.2,green:0.95,blue:1)
    private let pink = Color(red:1,green:0.25,blue:0.6)

    private func arcade(_ size: CGFloat) -> Font { .system(size:size,weight:.black,design:.monospaced) }

    private func text(_ value: Int) -> String { jumps ? String(localized:"\(value) PTS") : raceTime(Double(value)/1000) }

    private var qualifies: Bool {
        guard let score, score > 0, rank == nil else { return false }
        guard rows.count >= 10, let last = rows.last else { return true }
        return jumps ? score > last.value : score < last.value
    }

    var body: some View {
        ScrollView {
            VStack(spacing:16) {
                HStack {
                    Spacer()
                    Button("Fermer",systemImage:"xmark") { dismiss() }.labelStyle(.iconOnly).frame(width:44,height:44)
                }
                Text("MEILLEURS SKIEURS").font(arcade(25)).foregroundStyle(pink).minimumScaleFactor(0.6).lineLimit(1)
                Text(verbatim:"\(title) · \(event.title)".uppercased()).font(arcade(16)).foregroundStyle(cyan)
                switch phase {
                case .loading, .sending: ProgressView().tint(amber).frame(minHeight:220)
                case .offline:
                    VStack(spacing:14) {
                        Text("TABLEAU INDISPONIBLE").font(arcade(17)).foregroundStyle(amber)
                        Text("Votre record reste enregistré sur cet appareil.").font(.footnote)
                        Button("Réessayer") { Task { await load() } }.bold().frame(minHeight:44)
                    }.frame(minHeight:220)
                case .ready:
                    // Saisie avant le tableau, sinon le clavier la recouvre.
                    if qualifies { entry }
                    table
                    if let rank { Text("RANG \(rank)").font(arcade(24)).foregroundStyle(amber) }
                }
            }.padding(20).frame(maxWidth:520).frame(maxWidth:.infinity)
        }
        .multilineTextAlignment(.center).foregroundStyle(.white)
        .background(Color(red:0.03,green:0.02,blue:0.1).ignoresSafeArea())
        .overlay { scanlines }
        .task { await load() }
        .onAppear { nickname = Self.clean(saved) }
    }

    // Lignes de balayage d'un écran cathodique.
    private var scanlines: some View {
        Canvas { context,size in
            for y in stride(from:0,to:size.height,by:4) {
                context.fill(Path(CGRect(x:0,y:y,width:size.width,height:1.4)),with:.color(.black.opacity(0.32)))
            }
        }.allowsHitTesting(false).ignoresSafeArea().accessibilityHidden(true)
    }

    private var table: some View {
        VStack(spacing:7) {
            ForEach(0..<10,id:\.self) { i in
                let row = i < rows.count ? rows[i] : nil
                HStack(spacing:10) {
                    Text(verbatim:"\(i+1)").frame(width:30,alignment:.trailing)
                    Text(verbatim:row?.nickname ?? "···").frame(maxWidth:.infinity,alignment:.leading)
                    Image(systemName:row.flatMap { SkiStyle(rawValue:$0.style)?.symbol } ?? "minus").opacity(row == nil ? 0 : 1).frame(width:24)
                    Text(verbatim:row.map { text($0.value) } ?? "-:--.--")
                }.font(arcade(18)).lineLimit(1).minimumScaleFactor(0.6)
                    .foregroundStyle(rank == i+1 ? amber : row == nil ? .white.opacity(0.3) : i == 0 ? pink : i < 3 ? cyan : .white)
                    .accessibilityElement(children:.combine)
            }
        }
    }

    private var entry: some View {
        VStack(spacing:12) {
            Text("VOTRE PSEUDO").font(arcade(18)).foregroundStyle(amber)
            if let score { Text(verbatim:text(score)).font(arcade(22)) }
            TextField("PSEUDO",text:$nickname,prompt:Text("PSEUDO").foregroundStyle(cyan.opacity(0.45)))
                .font(arcade(30)).foregroundStyle(cyan).tint(pink).multilineTextAlignment(.center)
                .textInputAutocapitalization(.characters).autocorrectionDisabled().textContentType(.none).submitLabel(.done)
                .padding(.vertical,10).overlay(alignment:.bottom) { Rectangle().fill(cyan).frame(height:3) }
                .frame(maxWidth:330)
                .onChange(of:nickname) { _,new in
                    let fixed = Self.clean(new)
                    if fixed != new { nickname = fixed }
                    refused = false
                }
            if refused { Text("Choisissez un autre pseudo.").font(.footnote.bold()).foregroundStyle(.orange) }
            Button { Task { await send() } } label: {
                Text("PUBLIER").font(arcade(20)).padding(.horizontal,26).frame(minHeight:50)
                    .foregroundStyle(.black).background(amber,in:RoundedRectangle(cornerRadius:6))
            }.disabled(final.count < 2).opacity(final.count < 2 ? 0.4 : 1)
            Text("Pseudo, score, discipline et piste seront publics sur kilomigo.com. Évitez votre vrai nom. Aucune position GPS n’est envoyée.")
                .font(.caption).foregroundStyle(.white.opacity(0.75))
        }.padding(.top,8)
    }

    private static func fetch(_ request: URLRequest) async throws -> Reply {
        var request = request
        request.timeoutInterval = 8
        let (data,response) = try await URLSession(configuration:.ephemeral).data(for:request)
        let reply = try JSONDecoder().decode(Reply.self,from:data)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 || reply.error == "pseudo" else { throw URLError(.badServerResponse) }
        return reply
    }

    private func load() async {
        phase = .loading
        let url = Self.endpoint.appending(queryItems:[.init(name:"run",value:run),.init(name:"board",value:jumps ? "jumps" : "time")])
        do {
            guard let scores = try await Self.fetch(URLRequest(url:url)).scores else { throw URLError(.badServerResponse) }
            rows = scores
            phase = .ready
        } catch { if !Task.isCancelled { phase = .offline } }
    }

    private func send() async {
        guard let score, phase == .ready else { return }
        phase = .sending
        let name = final
        saved = name
        do {
            var request = URLRequest(url:Self.endpoint)
            request.httpMethod = "POST"
            request.setValue("application/json",forHTTPHeaderField:"Content-Type")
            request.httpBody = try JSONEncoder().encode(Entry(run:run,board:jumps ? "jumps" : "time",nickname:name,
                                                             style:style.rawValue,value:score,length:length))
            let reply = try await Self.fetch(request)
            if let scores = reply.scores { rows = scores; rank = reply.rank } else { refused = true }
            phase = .ready
        } catch { phase = .offline }
    }
}
