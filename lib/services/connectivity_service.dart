import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';

class ConnectivityService {
  ConnectivityService._();

  static final ConnectivityService instance =
      ConnectivityService._();

  final Connectivity _connectivity = Connectivity();

  StreamSubscription<List<ConnectivityResult>>? _subscription;

  ConnectivityResult _currentResult = ConnectivityResult.none;

  ConnectivityResult get currentResult => _currentResult;

  Future<ConnectivityResult> checkConnection() async {
    final results = await _connectivity.checkConnectivity();

    if (results.contains(ConnectivityResult.wifi)) {
      _currentResult = ConnectivityResult.wifi;
    } else if (results.contains(ConnectivityResult.mobile)) {
      _currentResult = ConnectivityResult.mobile;
    } else {
      _currentResult = ConnectivityResult.none;
    }

    return _currentResult;
  }

  void startListening(
    void Function(ConnectivityResult result) onChanged,
  ) {
    _subscription?.cancel();

    _subscription = _connectivity.onConnectivityChanged.listen(
      (results) {
        if (results.contains(ConnectivityResult.wifi)) {
          _currentResult = ConnectivityResult.wifi;
        } else if (results.contains(ConnectivityResult.mobile)) {
          _currentResult = ConnectivityResult.mobile;
        } else {
          _currentResult = ConnectivityResult.none;
        }

        onChanged(_currentResult);
      },
    );
  }

  Future<void> dispose() async {
    await _subscription?.cancel();
    _subscription = null;
  }
}