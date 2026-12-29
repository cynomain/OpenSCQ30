import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openscq30_flutter/data/eq_import_parser.dart';
import 'package:openscq30_flutter/data/local_backup.dart';
import 'package:openscq30_flutter/data/openscq30_repository.dart';
import 'package:openscq30_flutter/models/openscq30_models.dart';
import 'package:openscq30_flutter/screens/app_shell.dart';
import 'package:openscq30_flutter/screens/devices_screen.dart';
import 'package:openscq30_flutter/screens/equalizer_screen.dart';
import 'package:openscq30_flutter/screens/overview_screen.dart';
import 'package:openscq30_flutter/state/app_controller.dart';
import 'package:openscq30_flutter/state/theme_controller.dart';
import 'package:openscq30_flutter/theme/ui_kit.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FlakyCodecSwitchRepo extends DemoFallbackRepository {
  bool dropOnNextSet = false;
  int connectCalls = 0;

  @override
  Future<DeviceStateSnapshot> connect(String macAddress) async {
    connectCalls++;
    return super.connect(macAddress);
  }

  @override
  Future<DeviceStateSnapshot> setSettings(
    List<({String settingId, Map<String, dynamic> value})> entries,
  ) async {
    if (dropOnNextSet) {
      dropOnNextSet = false;
      await super.disconnect();
      throw StateError('RFCOMM connection disconnected');
    }
    return super.setSettings(entries);
  }
}

void main() {
  testWidgets(
      'widescreen master-detail shows device hub on left and switches detail pane',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final themeController = ThemeController();
    final appController = AppController(repository: DemoFallbackRepository());
    await appController.initialize(enablePolling: false);

    expect(appController.pairedDevices, isEmpty);
    expect(appController.activeDevice, isNull);

    await appController.pairAndConnect(
      macAddress: '00:11:22:33:44:55',
      model: 'SoundcoreA3947',
      isDemo: true,
    );

    await tester.pumpWidget(
      OpenSCQ30App(
        appController: appController,
        themeController: themeController,
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));

    // Left hub: hero, battery bars, Ambient Sound, and Soundcore-style section cards
    expect(find.text('Soundcore Liberty 4 NC'), findsOneWidget);
    expect(find.text('Ambient Sound'), findsOneWidget);
    expect(find.text('Wind Noise Reduction'), findsOneWidget);
    expect(find.text('85%'), findsOneWidget);

    // Right pane defaults to Sound Effects (EQ)
    expect(find.text('Frequency Response'), findsOneWidget);
    expect(find.text('SOUNDCORE PRESETS'), findsOneWidget);
    expect(find.text('CUSTOM PROFILES'), findsOneWidget);
    expect(find.text('Import/Export'), findsOneWidget);

    // Switch right pane to Controls (Left / Right M3E toggle group)
    await tester.ensureVisible(find.text('Controls'));
    await tester.tap(find.text('Controls'));
    await tester.pumpAndSettle();
    expect(find.text('Left'), findsWidgets);
    expect(find.text('Right'), findsWidgets);

    // Switch right pane to Quick Presets
    await tester.ensureVisible(find.text('Quick Presets'));
    await tester.tap(find.text('Quick Presets'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Commute Max ANC'), findsWidgets);

    // Open Settings sheet from top bar
    await tester.tap(find.byIcon(Icons.settings_rounded));
    await tester.pumpAndSettle();
    expect(find.text('APPEARANCE'), findsOneWidget);
    expect(find.text('Dynamic'), findsOneWidget);
    expect(find.text('Expressive'), findsOneWidget);

    themeController.setSchemeVariant(DynamicSchemeVariant.vibrant);
    await tester.pump(const Duration(milliseconds: 200));
    expect(themeController.schemeVariant, DynamicSchemeVariant.vibrant);

    themeController.setThemeMode(AppThemeMode.dark);
    await tester.pump(const Duration(milliseconds: 300));
    expect(themeController.themeMode, AppThemeMode.dark);

    appController.dispose();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 200));
  });

  testWidgets('mobile renders main device hub and pushes Sound Effects & Controls',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(400, 860);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final themeController = ThemeController();
    final appController = AppController(repository: DemoFallbackRepository());
    await appController.initialize(enablePolling: false);

    await tester.pumpWidget(
      OpenSCQ30App(
        appController: appController,
        themeController: themeController,
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('No Soundcore Connected'), findsOneWidget);
    expect(find.text('Add Device'), findsOneWidget);

    await appController.pairAndConnect(
      macAddress: '00:11:22:33:44:55',
      model: 'SoundcoreA3947',
      isDemo: true,
    );
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Ambient Sound'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Sound Effects'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Sound Effects'), findsOneWidget);

    // Push Sound Effects sub-page
    await tester.tap(find.text('Sound Effects'));
    await tester.pumpAndSettle();
    expect(find.text('Frequency Response'), findsOneWidget);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('Frequency Response'), findsNothing);

    // Push Controls sub-page
    await tester.ensureVisible(find.text('Controls'));
    await tester.tap(find.text('Controls'));
    await tester.pumpAndSettle();
    expect(find.text('Left'), findsWidgets);
    expect(find.text('Right'), findsWidgets);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('Sound Effects'), findsOneWidget);

    // Push More Settings and verify toggling Dual Connections updates live
    await tester.ensureVisible(find.text('More Settings'));
    await tester.tap(find.text('More Settings'));
    await tester.pumpAndSettle();
    expect(find.text('Multipoint Dual Connections'), findsOneWidget);
    final beforeDual =
        (appController.activeDevice!.setting('dualConnections') as ToggleSetting)
            .value;
    await tester.ensureVisible(find.text('Multipoint Dual Connections'));
    await tester.tap(find.text('Multipoint Dual Connections'));
    await tester.pumpAndSettle();
    final afterDual =
        (appController.activeDevice!.setting('dualConnections') as ToggleSetting)
            .value;
    expect(afterDual, !beforeDual);

    appController.dispose();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 200));
  });

  test('auto-reconnects cleanly when codec switch drops connection', () async {
    final repo = _FlakyCodecSwitchRepo();
    final controller = AppController(repository: repo);
    await controller.initialize(enablePolling: false);
    await controller.pairAndConnect(
      macAddress: '00:11:22:33:44:55',
      model: 'SoundcoreA3947',
      isDemo: true,
    );
    expect(controller.activeDevice?.isConnected, isTrue);
    expect(repo.connectCalls, 1);

    // Simulate codec switch dropping RFCOMM mid-setting write
    repo.dropOnNextSet = true;
    await controller.updateSetting('ldac', encodeSettingValue('bool', false));
    expect(controller.isReconnecting, isTrue);
    expect(controller.errorMessage, isNull);

    // Wait for first stepped reconnect attempt (1.5s) to succeed
    await Future<void>.delayed(const Duration(milliseconds: 1700));
    expect(controller.isReconnecting, isFalse);
    expect(controller.activeDevice?.isConnected, isTrue);
    expect(controller.errorMessage, isNull);
    expect(repo.connectCalls, 2);

    controller.dispose();
  });

  test('parseBatteryPercent handles openscq30-lib fractions and percentages', () {
    expect(
      parseBatteryPercent(
        const InformationSetting(value: '9/10', translatedValue: '90%'),
      ),
      closeTo(0.9, 1e-6),
    );
    expect(
      parseBatteryPercent(
        const InformationSetting(value: '10/10', translatedValue: '100%'),
      ),
      closeTo(1.0, 1e-6),
    );
    expect(
      parseBatteryPercent(
        const InformationSetting(value: '5/10', translatedValue: '50%'),
      ),
      closeTo(0.5, 1e-6),
    );
    expect(
      parseBatteryPercent(
        const InformationSetting(value: '4/5', translatedValue: '80%'),
      ),
      closeTo(0.8, 1e-6),
    );
    expect(
      parseBatteryPercent(
        const InformationSetting(value: '85%', translatedValue: '85%'),
      ),
      closeTo(0.85, 1e-6),
    );
  });

  test('parseEqualizerImport converts OpenSCQ30, GraphicEQ, Parametric, Poweramp, and CSV',
      () {
    const spec = EqualizerSpec(
      bandHz: [100, 200, 400, 800, 1600, 3200, 6400, 12800],
      fractionDigits: 1,
      min: -60,
      max: 60,
    );

    // 1. OpenSCQ30 JSON
    final scq = parseEqualizerImport(
      '[{"name":"Harman","volumeAdjustments":[2.0,1.0,0.0,-1.0,0.5,1.5,2.0,1.0]}]',
      spec,
    );
    expect(scq, hasLength(1));
    expect(scq.first.name, 'Harman');
    expect(scq.first.toScaledInts(spec), [20, 10, 0, -10, 5, 15, 20, 10]);

    // 2. Wavelet / AutoEQ GraphicEQ
    final graphic = parseEqualizerImport(
      'GraphicEQ: 25 -2.0; 100 3.0; 400 0.0; 1600 -1.5; 6400 2.0; 12800 1.0',
      spec,
    );
    expect(graphic, hasLength(1));
    expect(graphic.first.dbValues[0], closeTo(3.0, 0.05));
    expect(graphic.first.dbValues[2], closeTo(0.0, 0.05));
    expect(graphic.first.dbValues[7], closeTo(1.0, 0.05));

    // 3. EqualizerAPO Parametric EQ
    final parametric = parseEqualizerImport(
      'Preamp: -1.0 dB\n'
      'Filter 1: ON PK Fc 100 Hz Gain 4.0 dB Q 1.4\n'
      'Filter 2: ON HSC Fc 6400 Hz Gain -2.0 dB Q 0.71',
      spec,
    );
    expect(parametric, hasLength(1));
    // At 100 Hz: ~ +4.0 dB peak + (-1.0 dB preamp) = ~ +3.0 dB
    expect(parametric.first.dbValues[0], closeTo(3.0, 0.25));
    // At 12.8 kHz: high shelf pulls below preamp
    expect(parametric.first.dbValues[7], lessThan(-2.0));

    // 4. Poweramp EQ JSON
    final poweramp = parseEqualizerImport(
      '[{"name":"Warm","bands":[{"frequency":100,"gain":3.5},{"frequency":1000,"gain":0.0},{"frequency":12800,"gain":-2.0}]}]',
      spec,
    );
    expect(poweramp, hasLength(1));
    expect(poweramp.first.name, 'Warm');
    expect(poweramp.first.dbValues[0], closeTo(3.5, 0.05));
    expect(poweramp.first.dbValues[7], closeTo(-2.0, 0.05));

    // 5. Plain CSV dB list
    final csv = parseEqualizerImport('1.0, 2.0, 0, -1, 0.5, 1.5, 2, -0.5', spec);
    expect(csv, hasLength(1));
    expect(csv.first.toScaledInts(spec), [10, 20, 0, -10, 5, 15, 20, -5]);
  });

  testWidgets('Windows renders custom title bar and invokes window channel',
      (WidgetTester tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);

    final calls = <String>[];
    const channel = MethodChannel('openscq30/window');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'isMaximized') return false;
      return null;
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    final themeController = ThemeController();
    final appController = AppController(repository: DemoFallbackRepository());
    await appController.initialize(enablePolling: false);

    await tester.pumpWidget(
      OpenSCQ30App(
        appController: appController,
        themeController: themeController,
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('OpenSC'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.remove_rounded));
    await tester.tap(find.byIcon(Icons.crop_square_rounded));
    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pump();

    expect(calls, containsAllInOrder(['isMaximized', 'minimize', 'toggleMaximize', 'close']));

    // Open Settings and pop via mouse back button
    await tester.tap(find.byIcon(Icons.settings_rounded));
    await tester.pumpAndSettle();
    expect(find.text('APPEARANCE'), findsOneWidget);

    final center = tester.getCenter(find.byType(Scaffold));
    final gesture = await tester.startGesture(
      center,
      kind: PointerDeviceKind.mouse,
      buttons: kBackMouseButton,
    );
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.text('APPEARANCE'), findsNothing);

    appController.dispose();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 100));
  });

  test('setAmbientModeByKind switches and cycles ambient modes and toggles live notification',
      () async {
    final controller = AppController(repository: DemoFallbackRepository());
    await controller.initialize(enablePolling: false);
    await controller.pairAndConnect(
      macAddress: '00:11:22:33:44:55',
      model: 'SoundcoreA3947',
      isDemo: true,
    );

    String currentMode() =>
        (controller.activeDevice!.setting('ambientSoundMode') as SelectSetting)
            .value
            .toLowerCase();

    await controller.setAmbientModeByKind('anc');
    expect(currentMode(), contains('noisecanceling'));

    await controller.setAmbientModeByKind('cycle');
    expect(currentMode(), contains('normal'));

    await controller.setAmbientModeByKind('cycle');
    expect(currentMode(), contains('transparency'));

    await controller.setAmbientModeByKind('cycle');
    expect(currentMode(), contains('noisecanceling'));

    expect(controller.liveNotificationEnabled, isFalse);
    controller.setLiveNotificationEnabled(true);
    expect(controller.liveNotificationEnabled, isTrue);
    controller.setLiveNotificationEnabled(false);
    expect(controller.liveNotificationEnabled, isFalse);

    controller.dispose();
  });

  test('offline startup auto-connect does not surface a scary error banner',
      () async {
    final repo = _OfflineRepo();
    final controller = AppController(repository: repo);
    await controller.initialize(enablePolling: false);
    expect(controller.activeDevice, isNull);
    expect(controller.errorMessage, isNull);

    // Explicit user connect shows a calm, plain-language notice instead of raw exception.
    await controller.connect('AA:BB:CC:DD:EE:FF');
    expect(controller.errorMessage, isNotNull);
    expect(controller.errorMessage, isNot(contains('StateError')));

    controller.dispose();
  });

  test('ambient mode action received before connect applies once connected',
      () async {
    final controller = AppController(repository: DemoFallbackRepository());
    await controller.initialize(enablePolling: false);

    // Simulate cold-start widget/tile tap arriving before device connects.
    await controller.setAmbientModeByKind('transparency');
    expect(controller.activeDevice, isNull);

    await controller.pairAndConnect(
      macAddress: '00:11:22:33:44:55',
      model: 'SoundcoreA3947',
      isDemo: true,
    );
    await Future<void>.delayed(Duration.zero);

    final mode =
        (controller.activeDevice!.setting('ambientSoundMode') as SelectSetting)
            .value
            .toLowerCase();
    expect(mode, contains('transparency'));

    controller.dispose();
  });

  test('EQ importer handles malformed JSON types, GraphicEQ whitespace, 2-col pairs, Nyquist, and 1-band spec',
      () {
    const spec8 = EqualizerSpec(
      bandHz: [100, 200, 400, 800, 1600, 3200, 6400, 12800],
      fractionDigits: 1,
      min: -60,
      max: 60,
    );
    const spec1 = EqualizerSpec(
      bandHz: [1000],
      fractionDigits: 1,
      min: -60,
      max: 60,
    );

    // Non-string name and non-num preamp should not throw TypeError.
    final badJson = parseEqualizerImport(
      '{"name": 123, "preamp": "0.0", "bands": [{"frequency": 100, "gain": 2.0}]}',
      spec8,
    );
    expect(badJson, hasLength(1));
    expect(badJson.first.dbValues.first, closeTo(2.0, 0.1));

    // GraphicEQ with header and space before colon should ignore header numbers.
    final graphic = parseEqualizerImport(
      '# AutoEQ v2\nGraphicEQ : 100 1.5; 1000 -1.5; 10000 0.5',
      spec8,
    );
    expect(graphic, hasLength(1));
    expect(graphic.first.dbValues.first, closeTo(1.5, 0.1));

    // Two-column frequency/gain pairs without "Hz" should parse as Frequency Pairs.
    final pairs = parseEqualizerImport(
      '100 2.0\n400 -1.5\n3200 1.0',
      spec8,
    );
    expect(pairs, hasLength(1));
    expect(pairs.first.formatLabel, contains('Frequency Pairs'));
    expect(pairs.first.dbValues[0], closeTo(2.0, 0.1));
    expect(pairs.first.dbValues[2], closeTo(-1.5, 0.1));

    // Parametric filter at/above Nyquist (24000 Hz) must stay finite and JSON-encodable.
    final nyquist = parseEqualizerImport(
      'Filter 1: ON PK Fc 24000 Hz Gain 5.0 dB Q 1.0',
      spec8,
    );
    expect(nyquist, hasLength(1));
    expect(nyquist.first.dbValues.every((v) => v.isFinite), isTrue);
    expect(ParsedEqProfile.encodeOpenScq30Json(nyquist, spec8), isNotEmpty);

    // 1-band EqualizerSpec resampling must not divide by zero.
    final oneBand = parseEqualizerImport('1.0, 2.0, 3.0', spec1);
    expect(oneBand, hasLength(1));
    expect(oneBand.first.dbValues, equals([2.0]));
  });

  test('SelectOptions.labelAt falls back safely when localizedOptions is shorter',
      () {
    const opts = SelectOptions(
      options: ['a', 'b'],
      localizedOptions: ['Alpha'],
    );
    expect(opts.labelAt(0), 'Alpha');
    expect(opts.labelAt(1), 'b');
  });

  test('disconnect during slow connect does not resurrect device', () async {
    final repo = _SlowConnectRepo();
    final controller = AppController(repository: repo);
    await controller.initialize(autoConnect: false, enablePolling: false);

    final connectFuture = controller.connect('00:11:22:33:44:55');
    await controller.disconnect();
    repo.completeConnect();
    await connectFuture;

    expect(controller.activeDevice, isNull);
    expect(controller.isBusy, isFalse);
    controller.dispose();
  });

  test('revision poll retries after transient deviceState failure', () async {
    final repo = _FlakyPollRepo();
    final controller = AppController(repository: repo);
    await controller.initialize(autoConnect: false, enablePolling: true);
    await controller.pairAndConnect(
      macAddress: '00:11:22:33:44:55',
      model: 'SoundcoreA3947',
      isDemo: true,
    );

    repo.bumpRemoteRevision();
    // Wait for first poll (throws) and second poll (succeeds).
    await Future<void>.delayed(const Duration(milliseconds: 1200));
    expect(repo.deviceStateCalls, greaterThanOrEqualTo(2));
    expect(controller.activeDevice?.revision, repo.pollRevision());

    controller.dispose();
  });

  test('applyArtificialPreamp shifts all bands and clamps to range', () {
    expect(
      applyArtificialPreamp([30, 10, 0, -50], -20, min: -60, max: 60),
      equals([10, -10, -20, -60]),
    );
    expect(
      applyArtificialPreamp([45, 0, -20], 30, min: -60, max: 60),
      equals([60, 30, 10]),
    );
  });

  testWidgets(
      'EqualizerScreen applies saved custom profile with string value and renders Preamp slider',
      (tester) async {
    final repo = _RecordingRepo();
    final controller = AppController(repository: repo);
    await controller.initialize(autoConnect: false, enablePolling: false);
    await controller.pairAndConnect(
      macAddress: '00:11:22:33:44:55',
      model: 'SoundcoreA3947',
      isDemo: true,
    );

    // Save a custom profile with distinct bands, then flatten so applying it changes bands.
    await controller.updateSetting(
      'volumeAdjustments',
      encodeSettingValue('i16Vec', [30, 20, 10, 0, 0, 10, 20, 30]),
    );
    await controller.updateSetting(
      'customEqualizerProfile',
      encodeSettingValue('modifiableSelectCommand', {
        'type': 'add',
        'name': 'My V-Shape',
      }),
    );
    await controller.updateSetting(
      'volumeAdjustments',
      encodeSettingValue('i16Vec', [0, 0, 0, 0, 0, 0, 0, 0]),
    );
    repo.recorded.clear();

    await tester.pumpWidget(
      MaterialApp(home: EqualizerScreen(controller: controller)),
    );
    await tester.pumpAndSettle();

    expect(find.text('Preamp'), findsOneWidget);
    expect(find.text('0.0 dB'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('My V-Shape'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('My V-Shape'));
    await tester.pumpAndSettle();

    expect(repo.recorded, isNotEmpty);
    final call = repo.recorded.last;
    expect(call.settingId, 'customEqualizerProfile');
    expect(call.value['type'], 'string');
    expect(call.value['value'], 'My V-Shape');

    final eq =
        controller.activeDevice!.setting('volumeAdjustments') as EqualizerSetting;
    expect(eq.values, equals([30, 20, 10, 0, 0, 10, 20, 30]));

    controller.dispose();
  });

  testWidgets('showAppSheet renders native M3 modal sheet with Flexible body',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => TextButton(
              onPressed: () => showAppSheet<void>(
                context: ctx,
                builder: (_) => const Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('Sheet Title'),
                    Flexible(
                      child: SingleChildScrollView(
                        child: Text('Scrollable Body'),
                      ),
                    ),
                  ],
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(find.text('Sheet Title'), findsOneWidget);
    expect(find.text('Scrollable Body'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'add-device sheet sorts Soundcore matches first and stays open on pair error',
      (tester) async {
    final repo = _OnboardingFailRepo();
    final controller = AppController(repository: repo);
    await controller.initialize(autoConnect: false, enablePolling: false);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => TextButton(
              onPressed: () => showAddDeviceSheet(ctx, controller),
              child: const Text('Add'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();

    expect(find.text('Select Your Model'), findsOneWidget);
    await tester.tap(find.text('Soundcore Liberty 4 NC'));
    await tester.pumpAndSettle();

    // Matching model should be tagged Suggested and sorted above unrelated devices.
    final suggestedFinder = find.textContaining('Suggested');
    expect(suggestedFinder, findsOneWidget);
    final suggestedY = tester.getTopLeft(suggestedFinder).dy;
    final watchY = tester.getTopLeft(find.text('Galaxy Watch')).dy;
    expect(suggestedY, lessThan(watchY));

    // Failing pairAndConnect must keep the sheet open and show the error inline.
    await tester.tap(find.text('Pair').first);
    await tester.pumpAndSettle();

    expect(find.textContaining('Pairing failed'), findsOneWidget);
    expect(find.text('Pair'), findsNWidgets(2));

    controller.dispose();
  });

  test('isSettingAvailable gates on connection and parent toggles', () {
    DeviceStateSnapshot makeSnap({
      required bool connected,
      required bool limitVol,
      required bool spatial,
    }) =>
        DeviceStateSnapshot(
          macAddress: '00:11:22:33:44:55',
          model: 'SoundcoreA3947',
          modelName: 'Liberty 4 NC',
          isConnected: connected,
          revision: 1,
          categories: {
            'limitHighVolume': {
              'limitHighVolume': ToggleSetting(value: limitVol),
              'limitHighVolumeDbLimit':
                  const RangeSetting(min: 80, max: 100, step: 5, value: 85),
              'limitHighVolumeRefreshRate': const SelectSetting(
                select: SelectOptions(
                  options: ['RealTime'],
                  localizedOptions: ['Real Time'],
                ),
                value: 'RealTime',
              ),
            },
            'equalizer': {
              'spatialAudio': ToggleSetting(value: spatial),
              'spatialAudioMode': const SelectSetting(
                select: SelectOptions(
                  options: ['Music'],
                  localizedOptions: ['Music'],
                ),
                value: 'Music',
              ),
            },
          },
          categoryTitles: const {},
          settingTitles: const {},
          quickPresets: const [],
        );

    final disconnected =
        makeSnap(connected: false, limitVol: true, spatial: true);
    expect(disconnected.isSettingAvailable('limitHighVolume'), isFalse);
    expect(disconnected.isSettingAvailable('limitHighVolumeDbLimit'), isFalse);
    expect(disconnected.isSettingAvailable('spatialAudioMode'), isFalse);

    final togglesOff =
        makeSnap(connected: true, limitVol: false, spatial: false);
    expect(togglesOff.isSettingAvailable('limitHighVolume'), isTrue);
    expect(togglesOff.isSettingAvailable('limitHighVolumeDbLimit'), isFalse);
    expect(
        togglesOff.isSettingAvailable('limitHighVolumeRefreshRate'), isFalse);
    expect(togglesOff.isSettingAvailable('spatialAudio'), isTrue);
    expect(togglesOff.isSettingAvailable('spatialAudioMode'), isFalse);

    final togglesOn = makeSnap(connected: true, limitVol: true, spatial: true);
    expect(togglesOn.isSettingAvailable('limitHighVolumeDbLimit'), isTrue);
    expect(togglesOn.isSettingAvailable('spatialAudioMode'), isTrue);
  });

  testWidgets('EqualizerScreen persists preamp and edits saved custom profiles',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'eq_preamp_offset_00:11:22:33:44:55': -20,
      'eq_preamp_base_00:11:22:33:44:55': [
        '0',
        '0',
        '0',
        '0',
        '0',
        '0',
        '0',
        '0',
      ],
    });

    final repo = _RecordingRepo();
    final controller = AppController(repository: repo);
    await controller.initialize(autoConnect: false, enablePolling: false);
    await controller.pairAndConnect(
      macAddress: '00:11:22:33:44:55',
      model: 'SoundcoreA3947',
      isDemo: true,
    );
    // Match persisted preamp shifted bands (-2.0 dB = -20) + save a custom profile.
    await controller.updateSetting(
      'volumeAdjustments',
      encodeSettingValue('i16Vec', const [-20, -20, -20, -20, -20, -20, -20, -20]),
    );
    await controller.updateSetting(
      'customEqualizerProfile',
      encodeSettingValue('modifiableSelectCommand', {
        'type': 'add',
        'name': 'Old Name',
      }),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: EqualizerScreen(controller: controller),
      ),
    );
    await tester.pumpAndSettle();

    // Persisted preamp should be restored from SharedPreferences.
    expect(find.text('-2.0 dB'), findsOneWidget);

    // Scroll down to Custom Profiles and open Edit sheet.
    await tester.drag(find.byType(ListView).first, const Offset(0, -500));
    await tester.pumpAndSettle();

    expect(find.text('Old Name'), findsWidgets);
    await tester.tap(find.byTooltip('Edit profile').last);
    await tester.pumpAndSettle();

    expect(find.text('Edit Profile'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Renamed EQ');
    await tester.tap(find.text('Save').last);
    await tester.pumpAndSettle();

    expect(find.text('Renamed EQ'), findsWidgets);
    expect(find.text('Old Name'), findsNothing);

    controller.dispose();
  });

  test('normalizeEqBands shifts positive peak to 0 and leaves flat/cut curves intact', () {
    expect(
      normalizeEqBands([30, 10, -20, 0], min: -60, max: 60),
      [0, -20, -50, -30],
    );
    expect(
      normalizeEqBands([-10, -20, 0, -5], min: -60, max: 60),
      [-10, -20, 0, -5],
    );
  });

  test('SharedEqPayload and LocalSettingsBackup round-trip via opensc://v1/ URI and JSON', () async {
    SharedPreferences.setMockInitialValues({
      'eq_preamp_offset_AA:BB': -15,
      'eq_preamp_base_AA:BB': ['10', '20', '30', '20', '10', '0', '-5', '0'],
    });
    const spec8 = EqualizerSpec(
      bandHz: [100, 200, 400, 800, 1600, 3200, 6400, 12800],
      fractionDigits: 1,
      min: -60,
      max: 60,
    );
    const eqShare = SharedEqPayload(
      name: 'Warm Bass',
      bandHz: [100, 200, 400, 800, 1600, 3200, 6400, 12800],
      dbValues: [3.0, 2.0, 0.5, 0.0, -0.5, 1.0, 1.5, 0.5],
    );
    final eqUri = eqShare.encodeUri();
    expect(eqUri.startsWith(kOpenScUriPrefix), isTrue);

    final decodedEq = decodeOpenScPayload(eqUri);
    expect(decodedEq, isA<EqTransferPayload>());
    expect((decodedEq as EqTransferPayload).eq.name, 'Warm Bass');

    // parseEqualizerImport also accepts opensc://v1/ share links directly
    final parsed = parseEqualizerImport(eqUri, spec8);
    expect(parsed, hasLength(1));
    expect(parsed.first.name, 'Warm Bass');
    expect(parsed.first.toScaledInts(spec8).first, 30);

    // Corrupt URI is safely rejected
    expect(decodeOpenScPayload('opensc://v1/not-valid-base64!!!'), isNull);
    expect(parseEqualizerImport('opensc://v1/not-valid', spec8), isEmpty);

    // Selective LocalSettingsBackup capture + apply round-trip
    final srcTheme = ThemeController()
      ..setThemeMode(AppThemeMode.dark)
      ..setSchemeVariant(DynamicSchemeVariant.vibrant);
    final srcApp = AppController(repository: DemoFallbackRepository());
    await srcApp.initialize(enablePolling: false);
    srcApp.setLiveNotificationEnabled(true);

    final backup = await LocalSettingsBackup.capture(
      themeController: srcTheme,
      appController: srcApp,
      includeAppearance: true,
      includeNotifications: true,
      includeEqPreamps: true,
    );
    final syncUri = backup.encodeSyncUri();
    final decodedSync = decodeOpenScPayload(syncUri);
    expect(decodedSync, isA<SyncTransferPayload>());

    // Simulate a fresh target device with empty SharedPreferences
    SharedPreferences.setMockInitialValues({});
    final dstTheme = ThemeController();
    final dstApp = AppController(repository: DemoFallbackRepository());
    await dstApp.initialize(enablePolling: false);

    // Selective restore: apply appearance only, skip notifications
    final applied = await (decodedSync as SyncTransferPayload).backup.apply(
          themeController: dstTheme,
          appController: dstApp,
          applyAppearance: true,
          applyNotifications: false,
          applyEqPreamps: false,
        );
    expect(applied, ['Appearance']);
    expect(dstTheme.themeMode, AppThemeMode.dark);
    expect(dstTheme.schemeVariant, DynamicSchemeVariant.vibrant);
    expect(dstApp.liveNotificationEnabled, isFalse);

    srcApp.dispose();
    dstApp.dispose();
  });

  testWidgets('EqualizerScreen supports Normalize, A/B Flat bypass, Undo, Share QR, and File Import UI',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final repo = DemoFallbackRepository();
    final controller = AppController(repository: repo);
    await controller.initialize(enablePolling: false);
    await controller.pairAndConnect(
      macAddress: '00:11:22:33:44:55',
      model: 'SoundcoreA3947',
      isDemo: true,
    );
    await controller.updateSetting(
      'volumeAdjustments',
      encodeSettingValue('i16Vec', [30, 10, 0, -10, 0, 10, 20, 0]),
    );

    await tester.pumpWidget(
      MaterialApp(home: EqualizerScreen(controller: controller)),
    );
    await tester.pumpAndSettle();

    // Normalize shifts +3.0 dB peak down to 0.0 dB
    expect(find.text('Normalize'), findsOneWidget);
    await tester.tap(find.text('Normalize'));
    await tester.pumpAndSettle();
    var eq = controller.activeDevice!.setting('volumeAdjustments')
        as EqualizerSetting;
    expect(eq.values.first, 0);
    expect(eq.values[3], -40);

    // Undo restores previous curve
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    eq = controller.activeDevice!.setting('volumeAdjustments')
        as EqualizerSetting;
    expect(eq.values.first, 30);

    // A/B Flat bypasses to flat, then restores curve
    await tester.tap(find.text('A/B Flat'));
    await tester.pumpAndSettle();
    eq = controller.activeDevice!.setting('volumeAdjustments')
        as EqualizerSetting;
    expect(eq.values.every((v) => v == 0), isTrue);

    await tester.tap(find.text('Bypassed'));
    await tester.pumpAndSettle();
    eq = controller.activeDevice!.setting('volumeAdjustments')
        as EqualizerSetting;
    expect(eq.values.first, 30);

    // Open Share EQ sheet -> shows QR code and Copy Code
    await tester.tap(find.byTooltip('Share EQ'));
    await tester.pumpAndSettle();
    expect(find.byType(QrCodeCard), findsOneWidget);
    expect(find.text('Copy Code'), findsOneWidget);
    Navigator.of(tester.element(find.text('Copy Code'))).pop();
    await tester.pumpAndSettle();

    // Open Import/Export sheet -> shows From File button and export profile chip
    await tester.drag(find.byType(ListView).first, const Offset(0, -450));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Import/Export'));
    await tester.pumpAndSettle();
    expect(find.text('From File'), findsOneWidget);
    expect(find.text('Warm Vocal'), findsWidgets);

    controller.dispose();
  });

  testWidgets('Settings page opens Backup & Restore and QR Sync sheets',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final themeController = ThemeController();
    final appController = AppController(repository: DemoFallbackRepository());
    await appController.initialize(enablePolling: false);

    await tester.pumpWidget(
      OpenSCQ30App(
        appController: appController,
        themeController: themeController,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.settings_rounded));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(find.text('BACKUP & SYNC'), 200);
    expect(find.text('Backup & Restore'), findsOneWidget);
    expect(find.text('Sync via QR / Code'), findsOneWidget);

    await tester.tap(find.text('Sync via QR / Code'));
    await tester.pumpAndSettle();
    expect(find.byType(QrCodeCard), findsOneWidget);
    expect(find.text('Receive'), findsOneWidget);

    appController.dispose();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 200));
  });

  test('GraphicEQ and CSV encoders round-trip through parseEqualizerImport', () {
    const spec = EqualizerSpec(
      bandHz: [100, 200, 400, 800, 1600, 3200, 6400, 12800],
      fractionDigits: 1,
      min: -60,
      max: 60,
    );
    const bands = [25, 10, 0, -15, 5, 10, 20, -5];

    final graphic = ParsedEqProfile.encodeGraphicEq(bands, spec);
    expect(graphic, startsWith('GraphicEQ: 100 2.5;'));
    final parsedGraphic = parseEqualizerImport(graphic, spec);
    expect(parsedGraphic, hasLength(1));
    expect(parsedGraphic.first.toScaledInts(spec), bands);

    final csv = ParsedEqProfile.encodeCsv(bands, spec);
    expect(csv, '2.5, 1.0, 0.0, -1.5, 0.5, 1.0, 2.0, -0.5');
    final parsedCsv = parseEqualizerImport(csv, spec);
    expect(parsedCsv, hasLength(1));
    expect(parsedCsv.first.toScaledInts(spec), bands);
  });

  test('AppController remembers last connected device and syncs nicknames + Quick Presets', () async {
    SharedPreferences.setMockInitialValues({
      'last_connected_mac': '22:22:22:22:22:22',
    });
    final repo = DemoFallbackRepository();
    await repo.pair(const PairedDevice(
      macAddress: '11:11:11:11:11:11',
      model: 'SoundcoreA3947',
      isDemo: true,
    ));
    await repo.pair(const PairedDevice(
      macAddress: '22:22:22:22:22:22',
      model: 'SoundcoreA3040',
      isDemo: true,
    ));

    final controller = AppController(repository: repo);
    await controller.initialize(enablePolling: false);
    expect(controller.activeDevice?.macAddress, '22:22:22:22:22:22');

    controller.setDeviceNickname('22:22:22:22:22:22', 'Work Buds');
    expect(
      controller.displayNameFor('22:22:22:22:22:22', 'Soundcore Space Q45'),
      'Work Buds',
    );

    final theme = ThemeController();
    final backup = await LocalSettingsBackup.capture(
      themeController: theme,
      appController: controller,
      includeNicknames: true,
      includeQuickPresets: true,
    );
    expect(backup.hasDeviceNicknames, isTrue);
    expect(backup.hasQuickPresets, isTrue);

    final uri = backup.encodeSyncUri();
    final decoded = decodeOpenScPayload(uri) as SyncTransferPayload;

    SharedPreferences.setMockInitialValues({});
    final targetRepo = DemoFallbackRepository();
    final targetApp = AppController(repository: targetRepo);
    await targetApp.initialize(enablePolling: false);
    await targetApp.pairAndConnect(
      macAddress: '22:22:22:22:22:22',
      model: 'SoundcoreA3040',
      isDemo: true,
    );
    final applied = await decoded.backup.apply(
      themeController: ThemeController(),
      appController: targetApp,
      applyAppearance: false,
      applyNotifications: false,
      applyEqPreamps: false,
      applyNicknames: true,
      applyCustomEq: false,
      applyQuickPresets: true,
    );
    expect(applied, contains('Nicknames (1)'));
    expect(targetApp.nicknameFor('22:22:22:22:22:22'), 'Work Buds');

    controller.dispose();
    targetApp.dispose();
  });

  testWidgets('EQ band long-press sets exact dB and Overview shows one-tap Quick Preset chips',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(400, 860);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    SharedPreferences.setMockInitialValues({});
    final controller = AppController(repository: DemoFallbackRepository());
    await controller.initialize(enablePolling: false);
    await controller.pairAndConnect(
      macAddress: '00:11:22:33:44:55',
      model: 'SoundcoreA3947',
      isDemo: true,
    );
    controller.setDeviceNickname('00:11:22:33:44:55', 'Daily Buds');

    await tester.pumpWidget(
      OpenSCQ30App(
        appController: controller,
        themeController: ThemeController(),
      ),
    );
    await tester.pumpAndSettle();

    // Custom nickname and one-tap Quick Preset chips appear on Overview
    expect(find.text('Daily Buds'), findsWidgets);
    expect(find.text('Commute Max ANC'), findsOneWidget);

    // Open Sound Effects and long-press first band dB pill to type exact value
    await tester.scrollUntilVisible(
      find.text('Sound Effects'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('Sound Effects'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sound Effects'));
    await tester.pumpAndSettle();

    await tester.longPress(find.text('0.0').first);
    await tester.pumpAndSettle();
    expect(find.text('Set 100 Hz Gain'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '2.4');
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();

    final eq = controller.activeDevice!.setting('volumeAdjustments')
        as EqualizerSetting;
    expect(eq.values.first, 24);

    controller.dispose();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 200));
  });

  testWidgets('EqualizerScreen offers Save on unsaved custom EQ and Save + Save As after editing a saved profile',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final controller = AppController(repository: DemoFallbackRepository());
    await controller.initialize(enablePolling: false);
    await controller.pairAndConnect(
      macAddress: '00:11:22:33:44:55',
      model: 'SoundcoreA3947',
      isDemo: true,
    );
    // Start on an unsaved custom EQ curve (no preset or custom profile active)
    await controller.updateSetting(
      'volumeAdjustments',
      encodeSettingValue('i16Vec', [15, 5, 0, 0, 0, 0, 5, 10]),
    );

    await tester.pumpWidget(
      MaterialApp(home: EqualizerScreen(controller: controller)),
    );
    await tester.pumpAndSettle();

    // Unsaved custom curve shows Save chip in Frequency Response card
    expect(find.widgetWithText(ActionChip, 'Save'), findsOneWidget);
    expect(find.widgetWithText(ActionChip, 'Save As'), findsNothing);

    // Select saved profile "Warm Vocal", then tweak a band -> Modified + Save + Save As
    await controller.updateSetting(
      'customEqualizerProfile',
      encodeSettingValue('string', 'Warm Vocal'),
    );
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ActionChip, 'Save'), findsNothing);

    await tester.tap(find.text('Normalize'));
    await tester.pumpAndSettle();
    expect(find.text('Warm Vocal • Modified'), findsOneWidget);
    expect(find.widgetWithText(ActionChip, 'Save'), findsOneWidget);
    expect(find.widgetWithText(ActionChip, 'Save As'), findsOneWidget);

    // One-tap Save updates Warm Vocal and clears Modified state
    await tester.tap(find.widgetWithText(ActionChip, 'Save'));
    await tester.pumpAndSettle();
    final custom = controller.activeDevice!.setting('customEqualizerProfile')
        as ModifiableSelectSetting;
    expect(custom.value, 'Warm Vocal');
    expect(find.text('Warm Vocal • Modified'), findsNothing);

    controller.dispose();
  });
}

class _OnboardingFailRepo extends DemoFallbackRepository {
  @override
  Future<List<ConnectionDescriptor>> listDevices(
    String model, {
    required bool isDemo,
  }) async =>
      const [
        ConnectionDescriptor(name: 'Galaxy Watch', macAddress: '11:22:33:44:55:66'),
        ConnectionDescriptor(
          name: 'Soundcore Liberty 4 NC',
          macAddress: 'AA:BB:CC:DD:EE:FF',
        ),
      ];

  @override
  Future<DeviceStateSnapshot> connect(String macAddress) async {
    throw StateError('RFCOMM unavailable');
  }
}

class _RecordingRepo extends DemoFallbackRepository {
  final recorded = <({String settingId, Map<String, dynamic> value})>[];

  @override
  Future<DeviceStateSnapshot> setSettings(
    List<({String settingId, Map<String, dynamic> value})> entries,
  ) {
    recorded.addAll(entries);
    return super.setSettings(entries);
  }
}

class _OfflineRepo extends DemoFallbackRepository {
  @override
  Future<List<PairedDevice>> pairedDevices() async => const [
        PairedDevice(
          macAddress: 'AA:BB:CC:DD:EE:FF',
          model: 'SoundcoreA3947',
          isDemo: false,
        ),
      ];

  @override
  Future<DeviceStateSnapshot> connect(String macAddress) async {
    throw StateError('RFCOMM socket connect failed: read ret: -1');
  }
}

class _SlowConnectRepo extends DemoFallbackRepository {
  final _gate = Completer<void>();

  void completeConnect() {
    if (!_gate.isCompleted) _gate.complete();
  }

  @override
  Future<DeviceStateSnapshot> connect(String macAddress) async {
    await _gate.future;
    return super.connect(macAddress);
  }
}

class _FlakyPollRepo extends DemoFallbackRepository {
  int _extraRev = 0;
  int deviceStateCalls = 0;
  bool _failOnce = false;

  void bumpRemoteRevision() {
    _extraRev++;
    _failOnce = true;
  }

  @override
  int pollRevision() => super.pollRevision() + _extraRev;

  @override
  Future<DeviceStateSnapshot?> deviceState() async {
    deviceStateCalls++;
    if (_failOnce) {
      _failOnce = false;
      throw StateError('transient read error');
    }
    final base = await super.deviceState();
    if (base == null) return null;
    return DeviceStateSnapshot(
      macAddress: base.macAddress,
      model: base.model,
      modelName: base.modelName,
      isConnected: base.isConnected,
      revision: pollRevision(),
      categories: base.categories,
      categoryTitles: base.categoryTitles,
      settingTitles: base.settingTitles,
      quickPresets: base.quickPresets,
    );
  }
}
