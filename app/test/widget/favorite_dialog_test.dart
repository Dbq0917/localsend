import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/model/persistence/favorite_device.dart';
import 'package:localsend_app/model/state/nearby_devices_state.dart';
import 'package:localsend_app/model/state/settings_state.dart';
import 'package:localsend_app/provider/device_info_provider.dart';
import 'package:localsend_app/provider/favorites_provider.dart';
import 'package:localsend_app/provider/http_provider.dart';
import 'package:localsend_app/provider/logging/discovery_logs_provider.dart';
import 'package:localsend_app/provider/network/nearby_devices_provider.dart';
import 'package:localsend_app/provider/persistence_provider.dart';
import 'package:localsend_app/provider/settings_provider.dart';
import 'package:localsend_app/widget/dialogs/favorite_dialog.dart';
import 'package:localsend_isolates/isolate.dart';
import 'package:localsend_isolates/model/device.dart';
import 'package:localsend_isolates/rust/api/http.dart';
import 'package:localsend_isolates/rust/api/model.dart' as rust;
import 'package:mockito/mockito.dart';
import 'package:refena_flutter/refena_flutter.dart';

import '../mocks.mocks.dart';

class _Settings extends Fake implements SettingsState {
  @override
  bool get https => false;
}

class _TestSettingsService extends SettingsService {
  _TestSettingsService(super.persistence, this.testState);

  final SettingsState testState;

  @override
  SettingsState init() => testState;
}

class _UnavailableClient extends Mock implements RsHttpClient {
  bool registerCalled = false;

  @override
  Future<ResultWithPublicKeyRegisterResponseDto> register({
    required rust.ProtocolType protocol,
    required String ip,
    required int port,
    required rust.RegisterDto payload,
  }) async {
    registerCalled = true;
    throw StateError('device unavailable');
  }
}

class _FixedClient extends Mock implements RsHttpClient {
  _FixedClient(this.response);

  final ResultWithPublicKeyRegisterResponseDto response;
  String? lastIp;
  int? lastPort;

  @override
  Future<ResultWithPublicKeyRegisterResponseDto> register({
    required rust.ProtocolType protocol,
    required String ip,
    required int port,
    required rust.RegisterDto payload,
  }) async {
    lastIp = ip;
    lastPort = port;
    return response;
  }
}

/// Routes the pinned client used for favorites to the test [client].
class _TestHttpClientCollection extends HttpClientCollection {
  _TestHttpClientCollection(this.client) : super(privateKey: '', certificate: '', discovery: client);

  final RsHttpClient client;

  @override
  RsHttpClient pinnedTo(String fingerprint) => client;
}

class _SyncState extends Fake implements SyncState {}

class _TestNearbyDevicesService extends NearbyDevicesService {
  _TestNearbyDevicesService({
    required super.isolateController,
    required super.favoriteService,
    required super.discoveryLogs,
    required this.discoveredDevices,
  });

  final Map<String, Device> discoveredDevices;

  @override
  NearbyDevicesState init() => NearbyDevicesState(
    runningFavoriteScan: false,
    runningIps: const {},
    devices: discoveredDevices,
    signalingDevices: const {},
  );
}

ResultWithPublicKeyRegisterResponseDto _response({required String token}) {
  return ResultWithPublicKeyRegisterResponseDto(
    body: rust.RegisterResponseDto(
      alias: 'Office TV',
      version: '2.1',
      token: token,
      hasWebInterface: false,
    ),
  );
}

Device _discoveredDevice({required String fingerprint, required String ip, required int port}) {
  return Device(
    signalingId: null,
    ip: ip,
    version: '2.1',
    port: port,
    https: false,
    fingerprint: fingerprint,
    alias: 'Office TV',
    deviceModel: null,
    deviceType: DeviceType.desktop,
    download: false,
    channels: [HttpChannel(host: ip, port: port, https: false)],
  );
}

void main() {
  Future<void> pumpDialog(
    WidgetTester tester, {
    required List<FavoriteDevice> favorites,
    required RsHttpClient client,
    Map<String, Device> discovered = const {},
  }) async {
    final persistence = MockPersistenceService();
    when(persistence.getFavorites()).thenReturn(favorites);
    final settings = _Settings();

    await tester.pumpWidget(
      RefenaScope(
        overrides: [
          persistenceProvider.overrideWithValue(persistence),
          settingsProvider.overrideWithNotifier((ref) => _TestSettingsService(persistence, settings)),
          parentIsolateProvider.overrideWithNotifier((_) => IsolateController(initialState: ParentIsolateState.initial(_SyncState()))),
          nearbyDevicesProvider.overrideWithNotifier(
            (ref) => _TestNearbyDevicesService(
              isolateController: ref.notifier(parentIsolateProvider),
              favoriteService: ref.notifier(favoritesProvider),
              discoveryLogs: ref.notifier(discoveryLoggerProvider),
              discoveredDevices: discovered,
            ),
          ),
          deviceFullInfoProvider.overrideWithBuilder(
            (ref) => const Device(
              signalingId: null,
              ip: '192.168.1.100',
              version: '2.0',
              port: 53317,
              alias: 'This device',
              https: false,
              fingerprint: 'TEST',
              deviceModel: null,
              deviceType: DeviceType.desktop,
              download: false,
              channels: [],
            ),
          ),
          httpProvider.overrideWithBuilder(
            (ref) => _TestHttpClientCollection(client),
          ),
        ],
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(2.5)),
            child: child!,
          ),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showDialog<void>(context: context, builder: (_) => const FavoritesDialog()),
                child: const Text('Open favorites'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open favorites'));
    await tester.pumpAndSettle();
  }

  testWidgets('connection error remains scrollable in a short dialog with large text', (tester) async {
    tester.view.physicalSize = const Size(640, 280);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final favorites = List.generate(
      8,
      (index) => FavoriteDevice(
        id: '$index',
        fingerprint: '$index',
        ip: '192.168.1.${index + 1}',
        port: 53317,
        alias: 'Device $index',
      ),
    );
    final client = _UnavailableClient();
    await pumpDialog(tester, favorites: favorites, client: client);

    expect(find.text('Device 0\n(192.168.1.1)'), findsOneWidget);
    expect(tester.takeException(), isNull);
    final favoriteText = find.text('Device 0\n(192.168.1.1)');
    final visiblePart = tester.getRect(favoriteText).intersect(tester.getRect(find.byType(SingleChildScrollView).first));
    expect(visiblePart.height, greaterThan(20));
    await tester.tapAt(visiblePart.center);
    await tester.pumpAndSettle();

    expect(client.registerCalled, isTrue);
    expect(find.text(t.general.error), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.ensureVisible(find.byIcon(Icons.info));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.info).hitTestable(), findsOneWidget);
    await tester.tap(find.byIcon(Icons.info));
    await tester.pumpAndSettle();
    expect(find.textContaining('device unavailable'), findsOneWidget);
  });

  testWidgets('rejects another device answering on the favorite address', (tester) async {
    const favorite = FavoriteDevice(
      id: '1',
      fingerprint: 'TV',
      ip: '192.168.1.1',
      port: 53317,
      alias: 'Office TV',
    );
    final client = _FixedClient(_response(token: 'MEETING-ROOM'));
    await pumpDialog(tester, favorites: [favorite], client: client);

    await tester.tap(find.text('Office TV\n(192.168.1.1)'));
    await tester.pumpAndSettle();

    expect(client.lastIp, '192.168.1.1');
    expect(find.byType(FavoritesDialog), findsOneWidget);
    expect(find.text(t.general.error), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byIcon(Icons.info));
    await tester.pumpAndSettle();
    expect(find.textContaining(t.dialogs.favoriteDialog.fingerprintMismatch), findsOneWidget);
  });

  testWidgets('resolves the favorite address from discovery', (tester) async {
    const favorite = FavoriteDevice(
      id: '1',
      fingerprint: 'TV',
      ip: '192.168.1.1',
      port: 53317,
      alias: 'Office TV',
    );
    final client = _FixedClient(_response(token: 'TV'));
    await pumpDialog(
      tester,
      favorites: [favorite],
      client: client,
      discovered: {'TV': _discoveredDevice(fingerprint: 'TV', ip: '10.0.0.5', port: 53318)},
    );

    await tester.tap(find.text('Office TV\n(192.168.1.1)'));
    await tester.pumpAndSettle();

    expect(client.lastIp, '10.0.0.5');
    expect(client.lastPort, 53318);
    expect(find.byType(FavoritesDialog), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('keeps the user-fixed address and port', (tester) async {
    const favorite = FavoriteDevice(
      id: '1',
      fingerprint: 'TV',
      ip: '192.168.1.1',
      port: 53317,
      alias: 'Office TV',
      customIp: true,
      customPort: true,
    );
    final client = _FixedClient(_response(token: 'TV'));
    await pumpDialog(
      tester,
      favorites: [favorite],
      client: client,
      discovered: {'TV': _discoveredDevice(fingerprint: 'TV', ip: '10.0.0.5', port: 53318)},
    );

    await tester.tap(find.text('Office TV\n(192.168.1.1)'));
    await tester.pumpAndSettle();

    expect(client.lastIp, '192.168.1.1');
    expect(client.lastPort, 53317);
    expect(find.byType(FavoritesDialog), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
