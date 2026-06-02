//
//  ViewController.swift
//  Prayer App
//
//  Created by Naveed Tahir on 31/07/2025.
//

import UIKit
import UIKit
import UserNotifications

class ViewController: UIViewController {

    override func viewDidLoad() {
        super.viewDidLoad()
        // Do any additional setup after loading the view.
        let prayerVC = PrayerTimesViewController()
        navigationController?.pushViewController(prayerVC, animated: true)
    }


}



class PrayerTimesViewController: UIViewController {

    // MARK: - UI Elements
    
    private let tableView = UITableView()
    private let dateLabel = UILabel()
    private let hijriDateLabel = UILabel()
    private let locationLabel = UILabel()
    
    private var prayerTimes: [PrayerTime] = []
    private var nextPrayerTime: PrayerTime?
    
    // MARK: - Lifecycle
    
    override func viewDidLoad() {
        super.viewDidLoad()
        setupUI()
        loadPrayerTimes()
        requestNotificationPermission()
    }
    
    // MARK: - Setup
    
    private func setupUI() {
        view.backgroundColor = .systemBackground
        
        // Date Labels Stack
        let dateStack = UIStackView(arrangedSubviews: [dateLabel, hijriDateLabel, locationLabel])
        dateStack.axis = .vertical
        dateStack.alignment = .center
        dateStack.spacing = 8
        
        dateLabel.font = UIFont.preferredFont(forTextStyle: .title2)
        hijriDateLabel.font = UIFont.preferredFont(forTextStyle: .title3)
        locationLabel.font = UIFont.preferredFont(forTextStyle: .subheadline)
        locationLabel.textColor = .secondaryLabel
        
        // Table View
        tableView.dataSource = self
        tableView.delegate = self
        tableView.register(PrayerTimeCell.self, forCellReuseIdentifier: "PrayerTimeCell")
        tableView.rowHeight = 60
        tableView.tableFooterView = UIView()
        
        // Main Stack
        let mainStack = UIStackView(arrangedSubviews: [dateStack, tableView])
        mainStack.axis = .vertical
        mainStack.spacing = 20
        
        view.addSubview(mainStack)
        mainStack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            mainStack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 16),
            mainStack.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            mainStack.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            mainStack.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
    }
    
    // MARK: - Data Loading
    
    private func loadPrayerTimes() {
        // Show loading state
        dateLabel.text = "Loading prayer times..."
        hijriDateLabel.text = ""
        locationLabel.text = ""
        
        // Get today's prayer times
        PrayerManager.shared.getPrayerInfo { [weak self] info in
            guard let self = self, let info = info else {
                self?.showError()
                return
            }
            
            // Update date labels
            DispatchQueue.main.async {
                let formatter = DateFormatter()
                formatter.dateStyle = .full
                self.dateLabel.text = formatter.string(from: Date())
                self.hijriDateLabel.text = info.hijriDate
                
                let lat = String(format: "%.2f", info.coordinates.latitude)
                let lng = String(format: "%.2f", info.coordinates.longitude)
                self.locationLabel.text = "Location: \(lat), \(lng)"
            }
            
            // Get all prayer times including Qayam
            PrayerManager.shared.getAllPrayerTimes { [weak self] times in
                guard let self = self, let times = times else {
                    self?.showError()
                    return
                }
                
                DispatchQueue.main.async {
                    self.prayerTimes = times
                    self.tableView.reloadData()
                    
                    // Schedule notifications
                    PrayerManager.shared.updatePrayerNotifications()
                }
            }
            
            // Get next prayer for highlighting
            PrayerManager.shared.getNextPrayer { [weak self] nextPrayer in
                self?.nextPrayerTime = nextPrayer
                DispatchQueue.main.async {
                    self?.tableView.reloadData()
                }
            }
        }
    }
    
    private func showError() {
        DispatchQueue.main.async {
            self.dateLabel.text = "Failed to load prayer times"
            self.hijriDateLabel.text = "Please check your connection"
            self.locationLabel.text = ""
        }
    }
    
    // MARK: - Notifications
    
    private func requestNotificationPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, error in
            if granted {
                print("Notification permission granted")
            } else if let error = error {
                print("Notification permission error: \(error.localizedDescription)")
            }
        }
    }
}

// MARK: - UITableViewDataSource

extension PrayerTimesViewController: UITableViewDataSource {
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return prayerTimes.count
    }
    
    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "PrayerTimeCell", for: indexPath) as! PrayerTimeCell
        let prayerTime = prayerTimes[indexPath.row]
        
        // Configure cell
        cell.prayerNameLabel.text = prayerTime.name.displayName
        cell.timeLabel.text = formatTime(prayerTime.time)
        
        // Highlight next prayer
        let isNextPrayer = nextPrayerTime?.name == prayerTime.name
        cell.contentView.backgroundColor = isNextPrayer ? UIColor.systemTeal.withAlphaComponent(0.1) : .clear
        
        return cell
    }
    
    private func formatTime(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }
}

// MARK: - UITableViewDelegate

extension PrayerTimesViewController: UITableViewDelegate {
    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
    }
}

// MARK: - Custom Cell

class PrayerTimeCell: UITableViewCell {
    let prayerNameLabel = UILabel()
    let timeLabel = UILabel()
    
    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        
        // Prayer name label
        prayerNameLabel.font = UIFont.preferredFont(forTextStyle: .headline)
        
        // Time label
        timeLabel.font = UIFont.monospacedDigitSystemFont(ofSize: 17, weight: .medium)
        timeLabel.textAlignment = .right
        
        // Stack view
        let stack = UIStackView(arrangedSubviews: [prayerNameLabel, UIView(), timeLabel])
        stack.axis = .horizontal
        contentView.addSubview(stack)
        
        stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
            stack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 8),
            stack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -8)
        ])
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}
