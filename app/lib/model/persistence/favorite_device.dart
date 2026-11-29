import 'package:dart_mappable/dart_mappable.dart';
import 'package:uuid/uuid.dart';

part 'favorite_device.mapper.dart';

const _uuid = Uuid();

@MappableClass()
class FavoriteDevice with FavoriteDeviceMappable {
  final String id;
  final String fingerprint;
  final String ip;
  final int port;
  final String alias;

  /// If true, the alias was set by the user.
  /// If false, the alias is derived from the original device alias and
  /// should be updated when the original device alias changes.
  final bool customAlias;

  /// If true, the address was set by the user (e.g. a mapped address).
  /// If false, the address is the last one the device was discovered at
  /// and is refreshed when the device is discovered elsewhere.
  final bool customIp;

  /// If true, the port was set by the user (e.g. a fixed port mapping).
  /// If false, the port follows the one the device is discovered on.
  final bool customPort;

  const FavoriteDevice({
    required this.id,
    required this.fingerprint,
    required this.ip,
    required this.port,
    required this.alias,
    this.customAlias = false,
    this.customIp = false,
    this.customPort = false,
  });

  factory FavoriteDevice.fromValues({
    required String fingerprint,
    required String ip,
    required int port,
    required String alias,
    bool customIp = false,
    bool customPort = false,
  }) {
    return FavoriteDevice(
      id: _uuid.v1(),
      fingerprint: fingerprint,
      ip: ip,
      port: port,
      alias: alias,
      customAlias: false,
      customIp: customIp,
      customPort: customPort,
    );
  }

  static const fromJson = FavoriteDeviceMapper.fromJson;
}
