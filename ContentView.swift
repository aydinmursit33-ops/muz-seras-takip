import SwiftUI

enum KayitTuru: String, CaseIterable, Codable, Identifiable {
    case gubreleme = "Gübreleme"
    case ilaclama = "İlaçlama"
    case fisilAlimi = "Fişil Alımı"

    var id: String { rawValue }
}

struct SeraKaydi: Identifiable, Codable {
    var id = UUID()
    var tarih: Date
    var tur: KayitTuru
    var baslik: String
    var miktar: Double
    var birim: String
    var tutar: Double
    var not: String
}

struct HavaOzeti {
    let sicaklik: Double
    let nem: Double
    let ruzgar: Double
    let minSicaklik: Double
    let maxSicaklik: Double
}

struct OpenMeteoResponse: Decodable {
    struct CurrentData: Decodable {
        let temperature_2m: Double
        let relative_humidity_2m: Double
        let wind_speed_10m: Double
    }
    struct DailyData: Decodable {
        let temperature_2m_max: [Double]
        let temperature_2m_min: [Double]
    }
    let current: CurrentData
    let daily: DailyData
}

@MainActor
final class SeraYonetici: ObservableObject {
    @Published var kayitlar: [SeraKaydi] = [] {
        didSet { kaydetDosyaya() }
    }
    @Published var hava: HavaOzeti?
    @Published var havaYukleniyor = false
    @Published var havaHatasi: String?

    // Varsayılan koordinat: Serik / Antalya civarı
    @Published var enlem: String = "36.9165"
    @Published var boylam: String = "31.1045"

    private let dosyaAdi = "muz_serasi_kayitlari.json"

    init() {
        yukleDosyadan()
        Task { await havaDurumuGetir() }
    }

    private var dosyaURL: URL? {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?
            .appendingPathComponent(dosyaAdi)
    }

    private func kaydetDosyaya() {
        guard let url = dosyaURL else { return }
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = .prettyPrinted
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(kayitlar)
            try data.write(to: url, options: .atomic)
        } catch {
            print("Kayıt hatası: \(error.localizedDescription)")
        }
    }

    private func yukleDosyadan() {
        guard let url = dosyaURL, FileManager.default.fileManagerExists(atPath: url.path) else { return }
        do {
            let data = try Data(contentsOf: url)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            kayitlar = try decoder.decode([SeraKaydi].self, from: data)
        } catch {
            print("Okuma hatası: \(error.localizedDescription)")
        }
    }

    func kayitEkle(
        tarih: Date,
        tur: KayitTuru,
        baslik: String,
        miktar: Double,
        birim: String,
        tutar: Double,
        not: String
    ) {
        let yeni = SeraKaydi(
            tarih: tarih,
            tur: tur,
            baslik: baslik.trimmingCharacters(in: .whitespacesAndNewlines),
            miktar: miktar,
            birim: birim,
            tutar: tutar,
            not: not.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        kayitlar.insert(yeni, at: 0)
    }

    func kayitSil(at offsets: IndexSet, list: [SeraKaydi]) {
        let silinecekIDler = offsets.map { list[$0].id }
        kayitlar.removeAll { silinecekIDler.contains($0.id) }
    }

    func havaDurumuGetir() async {
        guard let lat = Double(enlem.replacingOccurrences(of: ",", with: ".")),
              let lon = Double(boylam.replacingOccurrences(of: ",", with: ".")) else {
            havaHatasi = "Geçerli enlem ve boylam girin."
            return
        }

        havaYukleniyor = true
        havaHatasi = nil

        let urlString =
        "https://api.open-meteo.com/v1/forecast?latitude=\(lat)&longitude=\(lon)&current=temperature_2m,relative_humidity_2m,wind_speed_10m&daily=temperature_2m_max,temperature_2m_min&timezone=Europe%2FIstanbul&forecast_days=1"

        guard let url = URL(string: urlString) else {
            havaHatasi = "Hava durumu adresi oluşturulamadı."
            havaYukleniyor = false
            return
        }

        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            let decoded = try JSONDecoder().decode(OpenMeteoResponse.self, from: data)
            hava = HavaOzeti(
                sicaklik: decoded.current.temperature_2m,
                nem: decoded.current.relative_humidity_2m,
                ruzgar: decoded.current.wind_speed_10m,
                minSicaklik: decoded.daily.temperature_2m_min.first ?? decoded.current.temperature_2m,
                maxSicaklik: decoded.daily.temperature_2m_max.first ?? decoded.current.temperature_2m
            )
        } catch {
            havaHatasi = "Hava verisi alınamadı: \(error.localizedDescription)"
        }

        havaYukleniyor = false
    }

    func aylikKayitlar(yil: Int, ay: Int) -> [SeraKaydi] {
        let takvim = Calendar.current
        return kayitlar.filter { item in
            let bilesen = takvim.dateComponents([.year, .month], from: item.tarih)
            return bilesen.year == yil && bilesen.month == ay
        }
    }

    func yillikKayitlar(yil: Int) -> [SeraKaydi] {
        let takvim = Calendar.current
        return kayitlar.filter { item in
            takvim.component(.year, from: item.tarih) == yil
        }
    }

    func toplamTutar(_ liste: [SeraKaydi]) -> Double {
        liste.reduce(0) { $0 + $1.tutar }
    }

    func tureGoreTutar(_ liste: [SeraKaydi], tur: KayitTuru) -> Double {
        liste.filter { $0.tur == tur }.reduce(0) { $0 + $1.tutar }
    }

    func tureGoreMiktar(_ liste: [SeraKaydi], tur: KayitTuru) -> Double {
        liste.filter { $0.tur == tur }.reduce(0) { $0 + $1.miktar }
    }
}

private extension FileManager {
    func fileManagerExists(atPath path: String) -> Bool {
        fileExists(atPath: path)
    }
}

struct ContentView: View {
    @StateObject private var yonetici = SeraYonetici()

    var body: some View {
        TabView {
            HavaVeKayitEkrani(yonetici: yonetici)
                .tabItem {
                    Label("Hava & Ekle", systemImage: "cloud.sun.fill")
                }

            RaporEkrani(yonetici: yonetici)
                .tabItem {
                    Label("Aylık / Yıllık", systemImage: "chart.bar.doc.horizontal")
                }
        }
    }
}

struct HavaVeKayitEkrani: View {
    @ObservedObject var yonetici: SeraYonetici

    @State private var tarih = Date()
    @State private var tur: KayitTuru = .gubreleme
    @State private var baslik = ""
    @State private var miktarMetin = ""
    @State private var birim = "kg"
    @State private var tutarMetin = ""
    @State private var not = ""
    @State private var uyariMesaji: String?

    private let birimler = ["kg", "L", "adet", "torba", "kasa"]

    var body: some View {
        NavigationStack {
            Form {
                Section("Sera Hava Durumu") {
                    HStack {
                        TextField("Enlem", text: $yonetici.enlem)
                            .keyboardType(.decimalPad)
                        TextField("Boylam", text: $yonetici.boylam)
                            .keyboardType(.decimalPad)
                        Button("Güncelle") {
                            Task { await yonetici.havaDurumuGetir() }
                        }
                    }

                    if yonetici.havaYukleniyor {
                        ProgressView("Hava durumu yükleniyor...")
                    } else if let hata = yonetici.havaHatasi {
                        Text(hata)
                            .foregroundStyle(.red)
                            .font(.footnote)
                    } else if let hava = yonetici.hava {
                        LabeledContent("Anlık Sıcaklık", value: String(format: "%.1f °C", hava.sicaklik))
                        LabeledContent("Günlük En Düşük / Yüksek", value: String(format: "%.1f °C / %.1f °C", hava.minSicaklik, hava.maxSicaklik))
                        LabeledContent("Nem", value: String(format: "%.0f%%", hava.nem))
                        LabeledContent("Rüzgar", value: String(format: "%.1f km/s", hava.ruzgar))
                    }
                }

                Section("Yeni Kayıt (Gübreleme / İlaçlama / Fişil)") {
                    DatePicker("Tarih", selection: $tarih, displayedComponents: .date)

                    Picker("Kayıt Türü", selection: $tur) {
                        ForEach(KayitTuru.allCases) { item in
                            Text(item.rawValue).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: tur) { _, yeniTur in
                        birim = (yeniTur == .fisilAlimi) ? "adet" : "kg"
                    }

                    TextField("Ürün / Girdi Adı (örn. 10-0-40, Fişil)", text: $baslik)

                    HStack {
                        TextField("Miktar", text: $miktarMetin)
                            .keyboardType(.decimalPad)
                        Picker("Birim", selection: $birim) {
                            ForEach(birimler, id: \.self) { b in
                                Text(b).tag(b)
                            }
                        }
                        .labelsHidden()
                    }

                    TextField("Tutar (TL)", text: $tutarMetin)
                        .keyboardType(.decimalPad)

                    TextField("Not (örn. 13 dekar, sisleme öncesi)", text: $not)

                    if let uyariMesaji {
                        Text(uyariMesaji)
                            .foregroundStyle(.red)
                            .font(.footnote)
                    }

                    Button("Kaydı Ekle") {
                        kaydetButonu()
                    }
                    .frame(maxWidth: .infinity)
                    .buttonStyle(.borderedProminent)
                }

                Section("Son Kayıtlar") {
                    if yonetici.kayitlar.isEmpty {
                        Text("Henüz kayıt eklenmedi.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(yonetici.kayitlar.prefix(10)) { kayit in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(kayit.baslik)
                                        .font(.headline)
                                    Spacer()
                                    Text(kayit.tur.rawValue)
                                        .font(.caption)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(Color.secondary.opacity(0.15))
                                        .clipShape(Capsule())
                                }
                                Text("\(kayit.tarih.formatted(date: .numeric, time: .omitted)) • \(String(format: "%.2f", kayit.miktar)) \(kayit.birim) • \(String(format: "%.2f", kayit.tutar)) TL")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                if !kayit.not.isEmpty {
                                    Text(kayit.not)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                        .onDelete { offsets in
                            yonetici.kayitSil(at: offsets, list: Array(yonetici.kayitlar.prefix(10)))
                        }
                    }
                }
            }
            .navigationTitle("Muz Sera Takip")
        }
    }

    private func kaydetButonu() {
        let temizBaslik = baslik.trimmingCharacters(in: .whitespacesAndNewlines)
        let miktar = Double(miktarMetin.replacingOccurrences(of: ",", with: ".")) ?? 0
        let tutar = Double(tutarMetin.replacingOccurrences(of: ",", with: ".")) ?? 0

        guard !temizBaslik.isEmpty else {
            uyariMesaji = "Lütfen ürün veya fişil adı girin."
            return
        }
        guard miktar > 0 else {
            uyariMesaji = "Miktar 0'dan büyük olmalıdır."
            return
        }

        uyariMesaji = nil
        yonetici.kayitEkle(
            tarih: tarih,
            tur: tur,
            baslik: temizBaslik,
            miktar: miktar,
            birim: birim,
            tutar: tutar,
            not: not
        )

        baslik = ""
        miktarMetin = ""
        tutarMetin = ""
        not = ""
    }
}

struct RaporEkrani: View {
    @ObservedObject var yonetici: SeraYonetici

    @State private var secilenYil: Int = Calendar.current.component(.year, from: Date())
    @State private var secilenAy: Int = Calendar.current.component(.month, from: Date())
    @State private var gorunumModu: Int = 0 // 0: Aylık, 1: Yıllık

    private let aylar = [
        (1, "Ocak"), (2, "Şubat"), (3, "Mart"), (4, "Nisan"),
        (5, "Mayıs"), (6, "Haziran"), (7, "Temmuz"), (8, "Ağustos"),
        (9, "Eylül"), (10, "Ekim"), (11, "Kasım"), (12, "Aralık")
    ]

    private var aktifKayitlar: [SeraKaydi] {
        gorunumModu == 0
            ? yonetici.aylikKayitlar(yil: secilenYil, ay: secilenAy)
            : yonetici.yillikKayitlar(yil: secilenYil)
    }

    var body: some View {
        NavigationStack {
            List {
                Section("Dönem Seçimi") {
                    Picker("Rapor Tipi", selection: $gorunumModu) {
                        Text("Aylık").tag(0)
                        Text("Yıllık").tag(1)
                    }
                    .pickerStyle(.segmented)

                    Stepper("Yıl: \(secilenYil)", value: $secilenYil, in: 2020...2035)

                    if gorunumModu == 0 {
                        Picker("Ay", selection: $secilenAy) {
                            ForEach(aylar, id: \.0) { ayNo, ayAd in
                                Text(ayAd).tag(ayNo)
                            }
                        }
                    }
                }

                Section("Özet") {
                    LabeledContent("Toplam Tutar", value: String(format: "%.2f TL", yonetici.toplamTutar(aktifKayitlar)))
                    LabeledContent("Gübreleme Tutarı", value: String(format: "%.2f TL", yonetici.tureGoreTutar(aktifKayitlar, tur: .gubreleme)))
                    LabeledContent("İlaçlama Tutarı", value: String(format: "%.2f TL", yonetici.tureGoreTutar(aktifKayitlar, tur: .ilaclama)))
                    LabeledContent("Fişil Alımı Tutarı", value: String(format: "%.2f TL", yonetici.tureGoreTutar(aktifKayitlar, tur: .fisilAlimi)))
                    LabeledContent("Toplam Fişil Miktarı", value: String(format: "%.0f", yonetici.tureGoreMiktar(aktifKayitlar, tur: .fisilAlimi)))
                }

                Section("Dönem Kayıtları (\(aktifKayitlar.count))") {
                    if aktifKayitlar.isEmpty {
                        Text("Seçili dönem için kayıt bulunamadı.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(aktifKayitlar) { kayit in
                            VStack(alignment: .leading, spacing: 4) {
                                Text("\(kayit.baslik) (\(kayit.tur.rawValue))")
                                    .font(.headline)
                                Text("\(kayit.tarih.formatted(date: .numeric, time: .omitted)) • \(String(format: "%.2f", kayit.miktar)) \(kayit.birim) • \(String(format: "%.2f", kayit.tutar)) TL")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .onDelete { offsets in
                            yonetici.kayitSil(at: offsets, list: aktifKayitlar)
                        }
                    }
                }
            }
            .navigationTitle("Aylık & Yıllık Rapor")
        }
    }
}
