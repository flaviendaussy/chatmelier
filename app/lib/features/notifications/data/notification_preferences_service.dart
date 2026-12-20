import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'notifications_push.dart';

/// User settings for on-device system notifications.
class NotificationPreferences {
  final bool postTastingEnabled;
  final bool apogeeAlertsEnabled;
  final bool sharedCellarActivityEnabled;
  final bool friendRequestsEnabled;
  final bool weekendSuggestionsEnabled;
  final bool lowStockAlertsEnabled;
  final bool quietHoursEnabled;
  final bool batchMultipleTastingsEnabled;

  /// Au plus une alerte de Chatmelier par jour (apogée, suggestions) ; les messages des
  /// amis et des caves partagées passent toujours. Une option, cochée d'office (Flavien,
  /// 11/10 : « que le plafond anti saturation ne soit qu'une option, pré-sélectionnée »).
  final bool plafondAntiSaturation;

  /// Alertes push réservées aux comptes administrateurs (`profiles.is_admin = true`).
  final bool adminFeedbackEnabled;
  final bool adminBugEnabled;
  final bool adminSignupEnabled;

  const NotificationPreferences({
    this.postTastingEnabled = true,
    this.apogeeAlertsEnabled = true,
    this.sharedCellarActivityEnabled = true,
    this.friendRequestsEnabled = true,
    this.weekendSuggestionsEnabled = true,
    this.lowStockAlertsEnabled = false,
    this.quietHoursEnabled = true,
    this.batchMultipleTastingsEnabled = true,
    this.plafondAntiSaturation = true,
    this.adminFeedbackEnabled = true,
    this.adminBugEnabled = true,
    this.adminSignupEnabled = true,
  });

  NotificationPreferences copyWith({
    bool? postTastingEnabled,
    bool? apogeeAlertsEnabled,
    bool? sharedCellarActivityEnabled,
    bool? friendRequestsEnabled,
    bool? weekendSuggestionsEnabled,
    bool? lowStockAlertsEnabled,
    bool? quietHoursEnabled,
    bool? batchMultipleTastingsEnabled,
    bool? plafondAntiSaturation,
    bool? adminFeedbackEnabled,
    bool? adminBugEnabled,
    bool? adminSignupEnabled,
  }) {
    return NotificationPreferences(
      postTastingEnabled: postTastingEnabled ?? this.postTastingEnabled,
      apogeeAlertsEnabled: apogeeAlertsEnabled ?? this.apogeeAlertsEnabled,
      sharedCellarActivityEnabled: sharedCellarActivityEnabled ?? this.sharedCellarActivityEnabled,
      friendRequestsEnabled: friendRequestsEnabled ?? this.friendRequestsEnabled,
      weekendSuggestionsEnabled: weekendSuggestionsEnabled ?? this.weekendSuggestionsEnabled,
      lowStockAlertsEnabled: lowStockAlertsEnabled ?? this.lowStockAlertsEnabled,
      quietHoursEnabled: quietHoursEnabled ?? this.quietHoursEnabled,
      batchMultipleTastingsEnabled: batchMultipleTastingsEnabled ?? this.batchMultipleTastingsEnabled,
      plafondAntiSaturation: plafondAntiSaturation ?? this.plafondAntiSaturation,
      adminFeedbackEnabled: adminFeedbackEnabled ?? this.adminFeedbackEnabled,
      adminBugEnabled: adminBugEnabled ?? this.adminBugEnabled,
      adminSignupEnabled: adminSignupEnabled ?? this.adminSignupEnabled,
    );
  }

  int get activeCount {
    int count = 0;
    if (postTastingEnabled) count++;
    if (apogeeAlertsEnabled) count++;
    if (sharedCellarActivityEnabled) count++;
    if (friendRequestsEnabled) count++;
    if (weekendSuggestionsEnabled) count++;
    if (lowStockAlertsEnabled) count++;
    return count;
  }
}

/// Service managing persistence of notification preferences.
class NotificationPreferencesService {
  static const _keyPrefix = 'notif_pref_';
  static const keyPostTasting = '${_keyPrefix}post_tasting';
  static const keyApogee = '${_keyPrefix}apogee';
  static const keySharedCellar = '${_keyPrefix}shared_cellar';
  static const keyFriends = '${_keyPrefix}friends';
  static const keyWeekend = '${_keyPrefix}weekend';
  static const keyLowStock = '${_keyPrefix}low_stock';
  static const keyQuietHours = '${_keyPrefix}quiet_hours';
  static const keyBatchTastings = '${_keyPrefix}batch_tastings';
  static const keyPlafond = '${_keyPrefix}plafond';
  static const keyAdminFeedback = '${_keyPrefix}admin_feedback';
  static const keyAdminBug = '${_keyPrefix}admin_bug';
  static const keyAdminSignup = '${_keyPrefix}admin_signup';
  static const keyPermissionPrompted = '${_keyPrefix}permission_prompted';

  final SharedPreferences _prefs;

  NotificationPreferencesService(this._prefs);

  NotificationPreferences loadPreferences() {
    return NotificationPreferences(
      postTastingEnabled: _prefs.getBool(keyPostTasting) ?? true,
      apogeeAlertsEnabled: _prefs.getBool(keyApogee) ?? true,
      sharedCellarActivityEnabled: _prefs.getBool(keySharedCellar) ?? true,
      friendRequestsEnabled: _prefs.getBool(keyFriends) ?? true,
      weekendSuggestionsEnabled: _prefs.getBool(keyWeekend) ?? true,
      lowStockAlertsEnabled: _prefs.getBool(keyLowStock) ?? false,
      quietHoursEnabled: _prefs.getBool(keyQuietHours) ?? true,
      batchMultipleTastingsEnabled: _prefs.getBool(keyBatchTastings) ?? true,
      plafondAntiSaturation: _prefs.getBool(keyPlafond) ?? true,
      adminFeedbackEnabled: _prefs.getBool(keyAdminFeedback) ?? true,
      adminBugEnabled: _prefs.getBool(keyAdminBug) ?? true,
      adminSignupEnabled: _prefs.getBool(keyAdminSignup) ?? true,
    );
  }

  Future<void> savePreferences(NotificationPreferences prefs) async {
    await _prefs.setBool(keyPostTasting, prefs.postTastingEnabled);
    await _prefs.setBool(keyApogee, prefs.apogeeAlertsEnabled);
    await _prefs.setBool(keySharedCellar, prefs.sharedCellarActivityEnabled);
    await _prefs.setBool(keyFriends, prefs.friendRequestsEnabled);
    await _prefs.setBool(keyWeekend, prefs.weekendSuggestionsEnabled);
    await _prefs.setBool(keyLowStock, prefs.lowStockAlertsEnabled);
    await _prefs.setBool(keyQuietHours, prefs.quietHoursEnabled);
    await _prefs.setBool(keyBatchTastings, prefs.batchMultipleTastingsEnabled);
    await _prefs.setBool(keyPlafond, prefs.plafondAntiSaturation);
    await _prefs.setBool(keyAdminFeedback, prefs.adminFeedbackEnabled);
    await _prefs.setBool(keyAdminBug, prefs.adminBugEnabled);
    await _prefs.setBool(keyAdminSignup, prefs.adminSignupEnabled);
  }

  bool hasPromptedPermission() {
    return _prefs.getBool(keyPermissionPrompted) ?? false;
  }

  Future<void> markPermissionPrompted() async {
    await _prefs.setBool(keyPermissionPrompted, true);
  }
}

/// Provider for NotificationPreferencesService.
final notificationPreferencesServiceProvider = FutureProvider<NotificationPreferencesService>((ref) async {
  final prefs = await SharedPreferences.getInstance();
  return NotificationPreferencesService(prefs);
});

/// Notifier provider exposing current preferences.
class NotificationPreferencesNotifier extends StateNotifier<NotificationPreferences> {
  SharedPreferences? _prefs;

  NotificationPreferencesNotifier() : super(const NotificationPreferences()) {
    _init();
  }

  Future<void> _init() async {
    _prefs = await SharedPreferences.getInstance();
    final service = NotificationPreferencesService(_prefs!);
    state = service.loadPreferences();
  }

  Future<void> updatePreference({
    bool? postTastingEnabled,
    bool? apogeeAlertsEnabled,
    bool? sharedCellarActivityEnabled,
    bool? friendRequestsEnabled,
    bool? weekendSuggestionsEnabled,
    bool? lowStockAlertsEnabled,
    bool? quietHoursEnabled,
    bool? batchMultipleTastingsEnabled,
    bool? plafondAntiSaturation,
    bool? adminFeedbackEnabled,
    bool? adminBugEnabled,
    bool? adminSignupEnabled,
  }) async {
    final updated = state.copyWith(
      postTastingEnabled: postTastingEnabled,
      apogeeAlertsEnabled: apogeeAlertsEnabled,
      sharedCellarActivityEnabled: sharedCellarActivityEnabled,
      friendRequestsEnabled: friendRequestsEnabled,
      weekendSuggestionsEnabled: weekendSuggestionsEnabled,
      lowStockAlertsEnabled: lowStockAlertsEnabled,
      quietHoursEnabled: quietHoursEnabled,
      batchMultipleTastingsEnabled: batchMultipleTastingsEnabled,
      plafondAntiSaturation: plafondAntiSaturation,
      adminFeedbackEnabled: adminFeedbackEnabled,
      adminBugEnabled: adminBugEnabled,
      adminSignupEnabled: adminSignupEnabled,
    );
    state = updated;
    _prefs ??= await SharedPreferences.getInstance();
    final service = NotificationPreferencesService(_prefs!);
    await service.savePreferences(updated);
    // Le serveur ne pousse rien de ce qui vient d'être coupé (lot N).
    unawaited(NotificationsPush.preferencesChangees());
  }

  Future<bool> hasPromptedPermission() async {
    _prefs ??= await SharedPreferences.getInstance();
    return NotificationPreferencesService(_prefs!).hasPromptedPermission();
  }

  Future<void> markPermissionPrompted() async {
    _prefs ??= await SharedPreferences.getInstance();
    await NotificationPreferencesService(_prefs!).markPermissionPrompted();
  }
}

/// Riverpod provider for NotificationPreferences.
final notificationPreferencesProvider =
    StateNotifierProvider<NotificationPreferencesNotifier, NotificationPreferences>((ref) {
  return NotificationPreferencesNotifier();
});
