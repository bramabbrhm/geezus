// ignore_for_file: avoid_dynamic_calls
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:timezone/data/latest_all.dart' as tz;

// Keys for SharedPreferences persistence
const _kHydrationEnabled = 'notif_hydration_enabled';
const _kHydrationIntervalHours = 'notif_hydration_interval_hours';
const _kRunEnabled = 'notif_run_enabled';
const _kRunHour = 'notif_run_hour';
const _kRunMinute = 'notif_run_minute';

// Stable notification IDs to prevent duplicates
const _kHydrationNotifId = 100;
const _kRunNotifId = 101;
const _kHydrationTestId = 300;
const _kRunTestId = 301;

// Single lazy instance stored as `dynamic` to bypass web stub type conflicts.
dynamic _sharedPlugin;

dynamic _plugin() {
  if (kIsWeb) return null;
  _sharedPlugin ??= FlutterLocalNotificationsPlugin();
  return _sharedPlugin;
}

bool _timezoneInitialized = false;

/// Result of a permission check/request.
enum NotifPermissionStatus {
  /// Permission granted — can send notification.
  granted,

  /// Permission denied but can still ask (first-time or rationale).
  denied,

  /// Permission permanently denied — user must go to app Settings.
  permanentlyDenied,

  /// Platform not supported (web).
  unsupported,
}

class NotificationService {
  // ---------------------------------------------------------------------------
  // Initialization
  // ---------------------------------------------------------------------------

  static Future<void> initNotification() async {
    if (kIsWeb) {
      debugPrint('NotificationService: skipped on Web platform.');
      return;
    }

    // Initialize timezone database
    if (!_timezoneInitialized) {
      tz.initializeTimeZones();
      _timezoneInitialized = true;
    }
    // Set local timezone to WIB (Asia/Jakarta) as default
    try {
      tz.setLocalLocation(tz.getLocation('Asia/Jakarta'));
    } catch (_) {
      // Fallback: keep UTC if location lookup fails
    }

    final p = _plugin();
    if (p == null) return;

    try {
      const androidSettings =
          AndroidInitializationSettings('@mipmap/ic_launcher');
      const iosSettings = DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      );
      const initSettings = InitializationSettings(
        android: androidSettings,
        iOS: iosSettings,
      );

      await p.initialize(
        initSettings,
        onDidReceiveNotificationResponse: _onNotificationResponse,
      );

      // Create Android notification channels with MAX importance for heads-up
      final typed = p as FlutterLocalNotificationsPlugin;
      final androidPlugin = typed
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>();
      if (androidPlugin != null) {
        await androidPlugin.createNotificationChannel(
          const AndroidNotificationChannel(
            'hydration_channel',
            'Pengingat Hidrasi',
            description: 'Notifikasi jadwal minum air putih harian',
            importance: Importance.max,
            playSound: true,
            enableVibration: true,
            showBadge: true,
          ),
        );
        await androidPlugin.createNotificationChannel(
          const AndroidNotificationChannel(
            'run_reminder_channel',
            'Jadwal Lari Harian',
            description: 'Notifikasi pengingat aktivitas lari harian',
            importance: Importance.max,
            playSound: true,
            enableVibration: true,
            showBadge: true,
          ),
        );
      }

      // Restore previously scheduled notifications after app restart
      await _restoreScheduledNotifications();
    } catch (e) {
      debugPrint('NotificationService init error: $e');
    }
  }

  static void _onNotificationResponse(NotificationResponse details) {
    debugPrint('Notification tapped: ${details.payload}');
  }

  // ---------------------------------------------------------------------------
  // Permission Handling
  // ---------------------------------------------------------------------------

  /// Check current notification permission status.
  /// Uses permission_handler as primary, then falls back to the plugin's own
  /// check so we still detect "granted" reliably on all Android versions.
  static Future<NotifPermissionStatus> getPermissionStatus() async {
    if (kIsWeb) return NotifPermissionStatus.unsupported;
    try {
      final status = await Permission.notification.status;
      if (status.isGranted) return NotifPermissionStatus.granted;
      if (status.isPermanentlyDenied) {
        return NotifPermissionStatus.permanentlyDenied;
      }

      // On Android < 13 `permission_handler` may return `denied` even when
      // notifications are on.  Double-check via the plugin itself.
      if (!kIsWeb) {
        try {
          final typed = _plugin() as FlutterLocalNotificationsPlugin?;
          if (typed != null) {
            final androidPlugin = typed
                .resolvePlatformSpecificImplementation<
                    AndroidFlutterLocalNotificationsPlugin>();
            if (androidPlugin != null) {
              final granted =
                  await androidPlugin.areNotificationsEnabled() ?? false;
              if (granted) return NotifPermissionStatus.granted;
            }
          }
        } catch (_) {}
      }

      return NotifPermissionStatus.denied;
    } catch (e) {
      debugPrint('getPermissionStatus error: $e');
      return NotifPermissionStatus.denied;
    }
  }

  /// Request notification permission.
  /// Returns the resulting [NotifPermissionStatus].
  static Future<NotifPermissionStatus> requestPermission() async {
    if (kIsWeb) return NotifPermissionStatus.unsupported;
    try {
      // First, check with the native plugin (reliable for Android < 13).
      if (!kIsWeb) {
        try {
          final typed = _plugin() as FlutterLocalNotificationsPlugin?;
          if (typed != null) {
            final androidPlugin = typed
                .resolvePlatformSpecificImplementation<
                    AndroidFlutterLocalNotificationsPlugin>();
            if (androidPlugin != null) {
              final granted =
                  await androidPlugin.areNotificationsEnabled() ?? false;
              if (granted) {
                debugPrint('Notification permission: already granted (plugin check)');
                return NotifPermissionStatus.granted;
              }
            }
          }
        } catch (_) {}
      }

      final current = await Permission.notification.status;
      if (current.isGranted) {
        debugPrint('Notification permission: already granted');
        return NotifPermissionStatus.granted;
      }
      if (current.isPermanentlyDenied) {
        debugPrint('Notification permission: permanently denied — open settings');
        return NotifPermissionStatus.permanentlyDenied;
      }

      // Show OS dialog
      final result = await Permission.notification.request();
      debugPrint('Notification permission request result: $result');

      if (result.isGranted) return NotifPermissionStatus.granted;
      if (result.isPermanentlyDenied) return NotifPermissionStatus.permanentlyDenied;
      return NotifPermissionStatus.denied;
    } catch (e) {
      debugPrint('requestPermission error: $e');
      return NotifPermissionStatus.denied;
    }
  }

  /// Open the app's notification settings page so the user can toggle it on.
  static Future<void> openSettings() async {
    await openAppSettings();
  }

  /// Simple bool check — true if permission is currently granted.
  static Future<bool> checkPermission() async {
    if (kIsWeb) return false;
    final status = await getPermissionStatus();
    return status == NotifPermissionStatus.granted;
  }

  // ---------------------------------------------------------------------------
  // Hydration Reminder
  // ---------------------------------------------------------------------------

  /// Schedule hydration reminder every [intervalHours] hours using
  /// [zonedSchedule] for precise timing. Cancels any existing one first.
  static Future<void> scheduleHydrationReminder(int intervalHours) async {
    if (kIsWeb) return;
    final p = _plugin();
    if (p == null) return;
    await cancelHydrationReminder();
    _ensureTimezone();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_kHydrationEnabled, true);
      await prefs.setInt(_kHydrationIntervalHours, intervalHours);

      // Schedule the first occurrence now + intervalHours
      final firstFire = tz.TZDateTime.now(tz.local)
          .add(Duration(hours: intervalHours));

      await (p as FlutterLocalNotificationsPlugin).zonedSchedule(
        id: _kHydrationNotifId,
        title: '💧 Waktunya Minum Air!',
        body: 'Jaga hidrasi tubuhmu. Minum 1-2 gelas air sekarang.',
        scheduledDate: firstFire,
        notificationDetails: _buildNotifDetails(
          channelId: 'hydration_channel',
          channelName: 'Pengingat Hidrasi',
          body: 'Jaga hidrasi tubuhmu. Minum 1-2 gelas air sekarang.',
        ),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        payload: 'hydration_screen',
        matchDateTimeComponents: null,
      );
      debugPrint('Hydration reminder scheduled (${intervalHours}h interval → $firstFire)');
    } catch (e) {
      debugPrint('scheduleHydrationReminder error: $e');
    }
  }

  /// Cancel hydration reminder and persist OFF state.
  static Future<void> cancelHydrationReminder() async {
    if (kIsWeb) return;
    final p = _plugin();
    if (p == null) return;
    try {
      await (p as FlutterLocalNotificationsPlugin).cancel(id: _kHydrationNotifId);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_kHydrationEnabled, false);
    } catch (e) {
      debugPrint('cancelHydrationReminder error: $e');
    }
  }

  // ---------------------------------------------------------------------------
  // Run Reminder
  // ---------------------------------------------------------------------------

  /// Schedule daily run reminder at [hour]:[minute] using [zonedSchedule]
  /// with [DateTimeComponents.time] so it repeats at the same time each day.
  static Future<void> scheduleRunReminder(int hour, int minute) async {
    if (kIsWeb) return;
    final p = _plugin();
    if (p == null) return;
    await cancelRunReminder();
    _ensureTimezone();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_kRunEnabled, true);
      await prefs.setInt(_kRunHour, hour);
      await prefs.setInt(_kRunMinute, minute);

      final now = tz.TZDateTime.now(tz.local);
      var scheduled = tz.TZDateTime(
          tz.local, now.year, now.month, now.day, hour, minute);
      // If the time has already passed today, schedule for tomorrow
      if (scheduled.isBefore(now)) {
        scheduled = scheduled.add(const Duration(days: 1));
      }

      await (p as FlutterLocalNotificationsPlugin).zonedSchedule(
        id: _kRunNotifId,
        title: '🏃 Siap Lari Hari Ini?',
        body: 'Boss Mingguan menunggu! Kumpulkan EXP lari sekarang.',
        scheduledDate: scheduled,
        notificationDetails: _buildNotifDetails(
          channelId: 'run_reminder_channel',
          channelName: 'Jadwal Lari Harian',
          body: 'Boss Mingguan menunggu! Kumpulkan EXP lari sekarang.',
        ),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        payload: 'run_screen',
        matchDateTimeComponents: DateTimeComponents.time, // repeat daily
      );
      debugPrint(
          'Run reminder scheduled at $hour:${minute.toString().padLeft(2, '0')} daily → $scheduled');
    } catch (e) {
      debugPrint('scheduleRunReminder error: $e');
    }
  }

  /// Cancel run reminder and persist OFF state.
  static Future<void> cancelRunReminder() async {
    if (kIsWeb) return;
    final p = _plugin();
    if (p == null) return;
    try {
      await (p as FlutterLocalNotificationsPlugin).cancel(id: _kRunNotifId);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_kRunEnabled, false);
    } catch (e) {
      debugPrint('cancelRunReminder error: $e');
    }
  }

  // ---------------------------------------------------------------------------
  // Immediate Test Notifications
  // ---------------------------------------------------------------------------

  /// Send immediate hydration test notification.
  /// Returns [NotifPermissionStatus] so the caller can react appropriately.
  static Future<NotifPermissionStatus> showHydrationReminder() async {
    if (kIsWeb) return NotifPermissionStatus.unsupported;
    final p = _plugin();
    if (p == null) return NotifPermissionStatus.unsupported;

    final status = await requestPermission();
    if (status != NotifPermissionStatus.granted) return status;

    try {
      await (p as FlutterLocalNotificationsPlugin).show(
        id: _kHydrationTestId,
        title: '💧 Waktunya Minum Air!',
        body: 'Jaga hidrasi tubuhmu. Minum 1-2 gelas air sekarang.',
        notificationDetails: _buildNotifDetails(
          channelId: 'hydration_channel',
          channelName: 'Pengingat Hidrasi',
          body: 'Jaga hidrasi tubuhmu. Minum 1-2 gelas air sekarang.',
        ),
        payload: 'hydration_screen',
      );
      debugPrint('Hydration test notification sent');
      return NotifPermissionStatus.granted;
    } catch (e) {
      debugPrint('showHydrationReminder error: $e');
      return NotifPermissionStatus.denied;
    }
  }

  /// Send immediate run test notification.
  /// Returns [NotifPermissionStatus] so the caller can react appropriately.
  static Future<NotifPermissionStatus> showRunReminder() async {
    if (kIsWeb) return NotifPermissionStatus.unsupported;
    final p = _plugin();
    if (p == null) return NotifPermissionStatus.unsupported;

    final status = await requestPermission();
    if (status != NotifPermissionStatus.granted) return status;

    try {
      await (p as FlutterLocalNotificationsPlugin).show(
        id: _kRunTestId,
        title: '🏃 Siap Lari Hari Ini?',
        body: 'Boss Mingguan menunggu! Kumpulkan EXP larimu sekarang.',
        notificationDetails: _buildNotifDetails(
          channelId: 'run_reminder_channel',
          channelName: 'Jadwal Lari Harian',
          body: 'Boss Mingguan menunggu! Kumpulkan EXP larimu sekarang.',
        ),
        payload: 'run_screen',
      );
      debugPrint('Run test notification sent');
      return NotifPermissionStatus.granted;
    } catch (e) {
      debugPrint('showRunReminder error: $e');
      return NotifPermissionStatus.denied;
    }
  }

  // ---------------------------------------------------------------------------
  // Persistence helpers
  // ---------------------------------------------------------------------------

  static Future<Map<String, dynamic>> loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    return {
      'hydration_enabled': prefs.getBool(_kHydrationEnabled) ?? false,
      'hydration_interval_hours': prefs.getInt(_kHydrationIntervalHours) ?? 2,
      'run_enabled': prefs.getBool(_kRunEnabled) ?? false,
      'run_hour': prefs.getInt(_kRunHour) ?? 7,
      'run_minute': prefs.getInt(_kRunMinute) ?? 0,
    };
  }

  static Future<void> _restoreScheduledNotifications() async {
    final settings = await loadSettings();
    if (settings['hydration_enabled'] == true) {
      await scheduleHydrationReminder(
          settings['hydration_interval_hours'] as int);
    }
    if (settings['run_enabled'] == true) {
      await scheduleRunReminder(
          settings['run_hour'] as int, settings['run_minute'] as int);
    }
  }

  // ---------------------------------------------------------------------------
  // Internal helpers
  // ---------------------------------------------------------------------------

  static void _ensureTimezone() {
    if (!_timezoneInitialized) {
      tz.initializeTimeZones();
      try {
        tz.setLocalLocation(tz.getLocation('Asia/Jakarta'));
      } catch (_) {}
      _timezoneInitialized = true;
    }
  }

  static NotificationDetails _buildNotifDetails({
    required String channelId,
    required String channelName,
    String body = '',
  }) {
    return NotificationDetails(
      android: AndroidNotificationDetails(
        channelId,
        channelName,
        // MAX importance + priority → heads-up (popup) notification
        importance: Importance.max,
        priority: Priority.max,
        icon: '@mipmap/ic_launcher',
        enableVibration: true,
        playSound: true,
        styleInformation: BigTextStyleInformation(
          body,
          contentTitle: null,
          htmlFormatBigText: false,
        ),
        ticker: 'Geezus',
      ),
      iOS: const DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
      ),
    );
  }
}
