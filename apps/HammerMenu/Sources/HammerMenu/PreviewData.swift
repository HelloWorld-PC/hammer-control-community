import Foundation
import HammerMenuCore

enum PreviewData {
    static var status: StatusReport {
        let json = """
        {
          "engine_version": "0.3.5",
          "last_run": 1765500000,
          "pending_updates": [
            {
              "app": "Slack",
              "app_id": "slack",
              "logo_url": "https://raw.githubusercontent.com/HelloWorld-PC/patch-engine/main/catalog/logos/slack.png",
              "installed_version": "4.41.0",
              "latest_version": "4.41.98",
              "deferrals_left": 2
            },
            {
              "app": "Google Chrome",
              "app_id": "chrome",
              "logo_url": "https://raw.githubusercontent.com/HelloWorld-PC/patch-engine/main/catalog/logos/chrome.png",
              "installed_version": "140.0.0",
              "latest_version": "141.0.0",
              "deferrals_left": 1
            },
            {
              "app": "Docker Desktop",
              "app_id": "docker",
              "logo_url": "https://raw.githubusercontent.com/HelloWorld-PC/patch-engine/main/catalog/logos/docker-desktop.png",
              "installed_version": "4.38.0",
              "latest_version": "4.39.0",
              "deferrals_left": 0
            }
          ],
          "pending_count": 3,
          "deferrals_left": 1,
          "last_error": null,
          "last_report": 1765500000,
          "last_report_error": null,
          "catalog": {
            "source": "https://github.com/HelloWorld-PC/hammer-control-community/releases/latest/download/catalog.json",
            "digest": "sha256:0f75bfbb888ddb83a104e138bfcb72a8800e4991126aac482adc552f3fb21e4c",
            "schema_version": 2,
            "loaded_at": 1765499000
          },
          "effective_interval_hours": 4,
          "last_check": 1765499900,
          "next_check": 1765514300,
          "apps": [
            {
              "app": "Slack",
              "app_id": "slack",
              "logo_url": "https://raw.githubusercontent.com/HelloWorld-PC/patch-engine/main/catalog/logos/slack.png",
              "manager": "hammer",
              "installed_version": "4.41.0",
              "latest_version": "4.41.98",
              "status": "update_available"
            },
            {
              "app": "Google Chrome",
              "app_id": "chrome",
              "logo_url": "https://raw.githubusercontent.com/HelloWorld-PC/patch-engine/main/catalog/logos/chrome.png",
              "manager": "hammer",
              "installed_version": "140.0.0",
              "latest_version": "141.0.0",
              "status": "update_available"
            },
            {
              "app": "Docker Desktop",
              "app_id": "docker",
              "logo_url": "https://raw.githubusercontent.com/HelloWorld-PC/patch-engine/main/catalog/logos/docker-desktop.png",
              "manager": "hammer",
              "installed_version": "4.38.0",
              "latest_version": "4.39.0",
              "status": "update_available"
            },
            {
              "app": "Microsoft Word",
              "app_id": "word",
              "manager": "jamf",
              "installed_version": "16.89",
              "status": "up_to_date"
            },
            {
              "app": "1Password",
              "app_id": "1password",
              "logo_url": "https://raw.githubusercontent.com/HelloWorld-PC/patch-engine/main/catalog/logos/1password.png",
              "manager": "jamf",
              "installed_version": "8.10.50",
              "status": "up_to_date"
            },
            {
              "app": "Xcode",
              "app_id": "xcode",
              "manager": "app_store",
              "installed_version": "16.2",
              "status": "up_to_date"
            }
          ],
          "managed_apps": [
            {
              "app": "Microsoft Word",
              "app_id": "word",
              "manager": "Jamf",
              "installed_version": "16.89"
            },
            {
              "app": "1Password",
              "app_id": "1password",
              "logo_url": "https://raw.githubusercontent.com/HelloWorld-PC/patch-engine/main/catalog/logos/1password.png",
              "manager": "Jamf",
              "installed_version": "8.10.50"
            }
          ],
          "app_history": [
            {
              "app": "Slack",
              "app_id": "slack",
              "entries": [
                {
                  "at": 1765400000,
                  "outcome": "installed",
                  "version": "4.41.98",
                  "detail": "Installed from the approved catalog."
                },
                {
                  "at": 1765300000,
                  "outcome": "deferred",
                  "version": "4.41.98",
                  "detail": "Deferred for 4 hours."
                }
              ]
            }
          ],
          "recent_runs": [
            {
              "at": 1765400000,
              "outcome": "installed",
              "installed": 2,
              "failed": 0,
              "detail": "Slack and Chrome updated."
            },
            {
              "at": 1765300000,
              "outcome": "partial",
              "installed": 1,
              "failed": 1,
              "detail": "Docker required a restart."
            }
          ],
          "posture": {
            "os_current": false,
            "os_installed": "macOS 27.2.1",
            "os_update": "macOS 27.3",
            "apps_current": false,
            "pending_apps": 3,
            "filevault": true,
            "firewall": false,
            "sip": true
          }
        }
        """

        return try! JSONDecoder().decode(StatusReport.self, from: Data(json.utf8))
    }

    static var doctor: DoctorReport {
        let json = """
        {
          "engine_version": "0.3.5",
          "checks": [
            { "name": "platform", "status": "ok", "detail": "macOS 15.2 on arm64" },
            { "name": "catalog", "status": "ok", "detail": "signed catalog loaded" },
            { "name": "helper", "status": "ok", "detail": "daemon loaded" },
            { "name": "schedule", "status": "warn", "detail": "next check is due in 20 minutes" }
          ],
          "summary": { "ok": 3, "warn": 1, "fail": 0 }
        }
        """

        return try! JSONDecoder().decode(DoctorReport.self, from: Data(json.utf8))
    }
}
