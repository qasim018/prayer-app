//
//  PrayerManager.swift
//  Al Quran
//
//  Created by Naveed Tahir on 31/07/2025.
//

import Foundation
import CoreLocation
import Adhan
import UserNotifications

class Commons {
    
    static var shared = Commons()
    
    // MARK: - Common Prayer Time
    
    var latitude = 33.738045
    var longitude = 73.084488
    var address = "Islamabad, Pakistan"
    var city = "Islamabad"
}

class PrayerManager: NSObject, CLLocationManagerDelegate {
    static let shared = PrayerManager()
    
    // MARK: - Properties
    
    private let locationManager = CLLocationManager()
    private var currentCoordinates: CLLocationCoordinate2D?
    private let fallbackCoordinates = CLLocationCoordinate2D(latitude: 24.8607, longitude: 67.0011)
    private let defaultTune = "Default"
    
    // MARK: - Initialization
    
    private override init() {
        super.init()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }
    
    // MARK: - Settings
    
    private var calculationMethod: CalculationMethod {
        get {
            let raw = UserDefaults.standard.string(forKey: "calc_method") ?? "karachi"
            return CalculationMethod(rawValue: raw) ?? .karachi
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: "calc_method")
        }
    }
    
    private var madhab: Madhab {
        get {
            let rawString = UserDefaults.standard.string(forKey: "madhab") ?? "1"
            let rawValue = Int(rawString) ?? 2
            return Madhab(rawValue: rawValue) ?? .hanafi
        }
        set {
            UserDefaults.standard.set(String(newValue.rawValue), forKey: "madhab")
        }
    }
    
    func setCalculationMethod(_ method: CalculationMethod) {
        calculationMethod = method
    }
    
    func setMadhab(_ madhab: Madhab) {
        self.madhab = madhab
    }
    
    // MARK: - Core Prayer Functions
    
    func getPrayerInfo(for date: Date = Date(), completion: @escaping (PrayerInfo?) -> Void) {
        resolveLocation { coordinate in
            let coordinates = Coordinates(latitude: coordinate.latitude, longitude: coordinate.longitude)
            var params = self.calculationMethod.params
            params.madhab = self.madhab
            
            let dateComponents = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: date)
            guard let prayerTimes = PrayerTimes(coordinates: coordinates, date: dateComponents, calculationParameters: params) else {
                completion(nil)
                return
            }
            
            let nextPrayer = prayerTimes.nextPrayer()
            let timeUntilNextPrayer: TimeInterval? = {
                guard let next = nextPrayer else { return nil }
                let nextTime = prayerTimes.time(for: next)
                let timeLeft = nextTime.timeIntervalSince(Date())
                return timeLeft > 0 ? timeLeft : nil
            }()
            
            let hijriDate = self.getHijriDate(for: date)
            let qayamTime = SunnahTimes(from: prayerTimes)?.lastThirdOfTheNight
            
            let info = PrayerInfo(
                times: prayerTimes,
                nextPrayer: nextPrayer,
                timeUntilNextPrayer: timeUntilNextPrayer,
                hijriDate: hijriDate,
                coordinates: coordinate,
                qayamTime: qayamTime
            )
            
            completion(info)
        }
    }
    
    func getNextPrayer(completion: @escaping (PrayerTime?) -> Void) {
        getPrayerInfo { info in
            guard let info = info, let nextPrayer = info.nextPrayer else {
                completion(nil)
                return
            }
            
            let nextTime = info.times.time(for: nextPrayer)
            let prayerName: PrayerName = {
                switch nextPrayer {
                case .fajr: return .fajr
                case .sunrise: return .sunrise
                case .dhuhr: return .dhuhr
                case .asr: return .asr
                case .maghrib: return .maghrib
                case .isha: return .isha
                }
            }()
            
            completion(PrayerTime(name: prayerName, time: nextTime))
        }
    }
    
    func getAllPrayerTimes(for date: Date = Date(), completion: @escaping ([PrayerTime]?) -> Void) {
        getPrayerTimes(for: date) { prayerTimes in
            guard let times = prayerTimes else {
                completion(nil)
                return
            }
            
            let qayamTime = SunnahTimes(from: times)?.lastThirdOfTheNight ?? Date()
            
            let prayerTimeList = [
                PrayerTime(name: .fajr, time: times.fajr),
                PrayerTime(name: .sunrise, time: times.sunrise),
                PrayerTime(name: .dhuhr, time: times.dhuhr),
                PrayerTime(name: .asr, time: times.asr),
                PrayerTime(name: .maghrib, time: times.maghrib),
                PrayerTime(name: .isha, time: times.isha),
                PrayerTime(name: .qayam, time: qayamTime)
            ]
            
            completion(prayerTimeList)
        }
    }
    
    func getHijriDate(for date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .islamicUmmAlQura)
        formatter.dateFormat = "dd MMMM yyyy"
        return formatter.string(from: date)
    }
    
    // MARK: - Location Management
    private var locationCompletionHandler: ((CLLocationCoordinate2D) -> Void)?

    func requestLocationAccess() {
        locationManager.delegate = self
        locationManager.requestWhenInUseAuthorization()
    }

    func resolveLocation(completion: @escaping (CLLocationCoordinate2D) -> Void) {
        locationCompletionHandler = completion
        
        switch locationManager.authorizationStatus {
        case .notDetermined:
            requestLocationAccess()
            
        case .authorizedWhenInUse, .authorizedAlways:
            if let location = locationManager.location {
                completion(location.coordinate)
            } else {
                locationManager.requestLocation()
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                    if let coordinate = self.locationManager.location?.coordinate {
                        completion(coordinate)
                    } else {
                        self.useTimeZoneFallback(completion: completion)
                    }
                }
            }
            
        case .denied, .restricted:
            useTimeZoneFallback(completion: completion)
            
        @unknown default:
            useTimeZoneFallback(completion: completion)
        }
    }

    // MARK: - CLLocationManagerDelegate

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let coordinate = locations.last?.coordinate else {
            useTimeZoneFallback(completion: locationCompletionHandler ?? { _ in })
            return
        }
        
        self.currentCoordinates = coordinate
        locationCompletionHandler?(coordinate)
        locationCompletionHandler = nil
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        print("❌ Location Error:", error.localizedDescription)
        useTimeZoneFallback(completion: locationCompletionHandler ?? { _ in })
        locationCompletionHandler = nil
    }

    @available(iOS 14.0, *)
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        resolveLocation(completion: locationCompletionHandler ?? { _ in })
    }

    
    // MARK: - Private Helpers
    
    private func useTimeZoneFallback(completion: @escaping (CLLocationCoordinate2D) -> Void) {
        TimezoneMapper.timeZoneToLatlong()
        
        let lat = Commons.shared.latitude
        let lng = Commons.shared.longitude
        
        if lat != 0 && lng != 0 {
            completion(CLLocationCoordinate2D(latitude: lat, longitude: lng))
        } else {
            print("⚠️ Warning: Timezone-to-LatLong fallback failed. Using Karachi as last resort.")
            completion(fallbackCoordinates)
        }
    }
    
    private func getPrayerTimes(for date: Date, completion: @escaping (PrayerTimes?) -> Void) {
        resolveLocation { coordinate in
            let coordinates = Coordinates(latitude: coordinate.latitude, longitude: coordinate.longitude)
            var params = self.calculationMethod.params
            params.madhab = self.madhab
            
            let dateComponents = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: date)
            let prayerTimes = PrayerTimes(coordinates: coordinates, date: dateComponents, calculationParameters: params)
            completion(prayerTimes)
        }
    }
    
    
    func updatePrayerNotifications(completion: (() -> Void)? = nil) {
        getPrayerInfo { [weak self] info in
            guard let self = self, let prayerTimes = info?.times else {
                completion?()
                return
            }
            
            // Prepare notification data
            self.prepareNotificationData(prayerTimes: prayerTimes)
            
            // Schedule notifications
            self.scheduleAllPrayerNotifications()
            
            completion?()
        }
    }
    
    /// Removes all pending prayer notifications
    func removeAllPrayerNotifications() {
        UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
    }
    
    /// Toggles notifications for a specific prayer
    func toggleNotification(for prayer: PrayerName, isEnabled: Bool, customSound: String? = nil) {
        var notifications = NotificationInfo.readData()
        
        if let index = notifications.firstIndex(where: { $0.prayerName == prayer.rawValue }) {
            notifications[index].notificationTune = isEnabled ? (customSound ?? defaultTune) : "Mute"
            NotificationInfo.saveData(info: notifications)
            
            // Reschedule notifications if needed
            if isEnabled {
                updatePrayerNotifications()
            }
        }
    }
    
    // MARK: - Private Notification Helpers
    
    private func prepareNotificationData(prayerTimes: PrayerTimes) {
        let qayamTime = SunnahTimes(from: prayerTimes)?.lastThirdOfTheNight ?? Date()
        
        let prayerTimeArray: [[Any]] = [
            [Prayer.fajr, prayerTimes.fajr],
            [Prayer.sunrise, prayerTimes.sunrise],
            [Prayer.dhuhr, prayerTimes.dhuhr],
            [Prayer.asr, prayerTimes.asr],
            [Prayer.maghrib, prayerTimes.maghrib],
            [Prayer.isha, prayerTimes.isha],
            ["Qayam", qayamTime]
        ]
        
        var notificationData = NotificationInfo.readData()
        
        // Initialize if empty
        if notificationData.isEmpty {
            notificationData = prayerTimeArray.enumerated().map { index, prayerData in
                let notification = NotificationInfo()
                notification.prayerName = formattedPrayerName(index: index)
                notification.prayerDateTime = prayerData.last as? Date ?? Date()
                
                // Set default sounds
                switch index {
                case 0: // Fajr
                    notification.notificationTune = "Assalatu Khairum Minan Naum"
                case 1: // Sunrise
                    notification.notificationTune = "Mute"
                default:
                    notification.notificationTune = defaultTune
                }
                
                return notification
            }
        } else {
            // Update existing times
            for (index, prayerData) in prayerTimeArray.enumerated() where index < notificationData.count {
                notificationData[index].prayerDateTime = prayerData.last as? Date ?? Date()
            }
            
            // Add Qayam if missing
            if notificationData.count == 6 {
                let qayamNotification = NotificationInfo()
                qayamNotification.prayerName = "Qayam"
                qayamNotification.notificationTune = defaultTune
                qayamNotification.prayerDateTime = qayamTime
                notificationData.append(qayamNotification)
            }
        }
        
        NotificationInfo.saveData(info: notificationData)
    }
    
    private func scheduleAllPrayerNotifications() {
        removeAllPrayerNotifications()
        
        let notifications = NotificationInfo.readData()
        for notification in notifications {
            scheduleNotification(notification)
        }
    }
    
    private func scheduleNotification(_ notification: NotificationInfo) {
        guard notification.notificationTune != "Mute" else { return }
        
        let content = UNMutableNotificationContent()
        content.title = "Prayer Time"
        content.body = "It's time for \(notification.prayerName)"
        
        // Configure sound based on setting
        if notification.notificationTune == "Default" {
            content.sound = .default
        } else if notification.notificationTune == "Assalatu Khairum Minan Naum" {
            content.sound = UNNotificationSound(named: UNNotificationSoundName("fajr_azan.mp3"))
        } else {
            content.sound = UNNotificationSound(named: UNNotificationSoundName("\(notification.notificationTune).mp3"))
        }
        
        let triggerDate = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute],
                                                        from: notification.prayerDateTime)
        let trigger = UNCalendarNotificationTrigger(dateMatching: triggerDate, repeats: false)
        
        let request = UNNotificationRequest(
            identifier: notification.prayerName,
            content: content,
            trigger: trigger
        )
        
        UNUserNotificationCenter.current().add(request) { error in
            if let error = error {
                print("Error scheduling \(notification.prayerName) notification: \(error.localizedDescription)")
            }
        }
    }
    
    private func formattedPrayerName(index: Int) -> String {
        switch index {
        case 0: return "Fajr"
        case 1: return "Sunrise"
        case 2: return "Dhuhr"
        case 3: return "Asr"
        case 4: return "Maghrib"
        case 5: return "Isha"
        case 6: return "Qayam"
        default: return "Prayer"
        }
    }
    
}

// MARK: - Supporting Types

struct PrayerInfo {
    let times: PrayerTimes
    let nextPrayer: Prayer?
    let timeUntilNextPrayer: TimeInterval?
    let hijriDate: String
    let coordinates: CLLocationCoordinate2D
    let qayamTime: Date?
}

struct PrayerTime {
    let name: PrayerName
    let time: Date
}

enum PrayerName: String, CaseIterable {
    case fajr = "Fajr"
    case sunrise = "Sunrise"
    case dhuhr = "Dhuhr"
    case asr = "Asr"
    case maghrib = "Maghrib"
    case isha = "Isha"
    case qayam = "Qayam"
    
    var displayName: String {
        return self.rawValue
    }
}


class NotificationInfo: NSObject, NSSecureCoding {
    
    static var supportsSecureCoding: Bool {
        return true
    }
    
    var jamatDateTime : Date?
    var prayerDateTime = Date()
    var notificationTune = "Mute"
    var prayerName = "Fajr"
    
    
    override init() {}
    
    init(Data: NotificationInfo) {
        
        jamatDateTime  = Data.jamatDateTime
        prayerDateTime  = Data.prayerDateTime
        notificationTune = Data.notificationTune
        prayerName = Data.prayerName
    }
    
    required convenience init(coder aDecoder: NSCoder) {
        
        let obj = NotificationInfo()
    
        obj.jamatDateTime = aDecoder.decodeObject(forKey: "jamatDateTime") as? Date
        obj.prayerDateTime = aDecoder.decodeObject(forKey: "prayerDateTime") as? Date ?? Date()
        obj.notificationTune = aDecoder.decodeObject(forKey: "notificationTune") as? String ?? ""
        obj.prayerName = aDecoder.decodeObject(forKey: "prayerName") as? String ?? ""

        self.init(Data: obj)
        
    }
    
    func encode(with coder: NSCoder) {

        coder.encode(self.jamatDateTime, forKey: "jamatDateTime")
        coder.encode(self.prayerDateTime, forKey: "prayerDateTime")
        coder.encode(self.notificationTune, forKey: "notificationTune")
        coder.encode(self.prayerName, forKey: "prayerName")
    }
    
    static func readData()  -> [NotificationInfo] {
        
        var data : [NotificationInfo] = []
        if let DataFromCache = UserDefaults.standard.object(forKey: "NotificationData") as? Data {
            do {
                let decodedTeams = try NSKeyedUnarchiver.unarchiveTopLevelObjectWithData(DataFromCache) as? [NotificationInfo] ??  []
                data = decodedTeams
            }
            catch { print(error) }
        }
        return data
    }
    
    static func saveData(info: [NotificationInfo]) {
        
        do {
            
            let userdefault = UserDefaults.standard
            let encodeData:Data = try NSKeyedArchiver.archivedData(withRootObject: info,requiringSecureCoding: supportsSecureCoding)
            
            userdefault.set(encodeData, forKey: "NotificationData")
            userdefault.synchronize()
        }
        catch { print(error) }
    }
    
}
