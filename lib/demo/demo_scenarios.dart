import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart';

const demoSeed = int.fromEnvironment('demo_seed', defaultValue: 42);

class DemoHttpError extends Response implements Exception {
  DemoHttpError(
    int status,
    int code,
    String message, {
    Map<String, String>? headers,
  }) : super(
          jsonEncode({
            'errors': [
              {'code': code, 'message': message},
            ],
          }),
          status,
          headers: {
            'content-type': 'application/json; charset=utf-8',
            ...?headers,
          },
        );
}

enum DemoScenario {
  normal('Normal network'),
  random('Occasional network errors'),
  likeTimeout('Time out the next like'),
  pageLimit('Rate-limit the next older home page'),
  loginOffline('Disconnect during the next login');

  const DemoScenario(this.label);
  final String label;
}

class DemoScenarios {
  DemoScenarios(this.seed, this.scenario, {this.simulateLatency = true});

  final int seed;
  final bool simulateLatency;
  DemoScenario scenario;
  final _attempts = <String, int>{};

  void select(DemoScenario value) {
    scenario = value;
    _attempts.clear();
  }

  Future<void> before(String operation, {bool older = false}) async {
    final selected = scenario;
    final key = older ? '$operation/older' : operation;
    final attempt = _attempts.update(key, (n) => n + 1, ifAbsent: () => 1);
    // Independent sequences keep parallel profile requests reproducible.
    final hash =
        key.codeUnits.fold<int>(seed, (h, c) => (h * 31 + c) & 0x7fffffff);
    final random = Random(hash ^ attempt);
    final latency = Duration(milliseconds: 90 + random.nextInt(240));
    if (simulateLatency) await Future<void>.delayed(latency);
    final randomFault =
        selected == DemoScenario.random && random.nextInt(12) == 0
            ? random.nextInt(3)
            : -1;
    final like =
        selected == DemoScenario.likeTimeout && operation == 'favorites/create';
    final limit = selected == DemoScenario.pageLimit &&
        older &&
        operation == 'statuses/home_timeline';
    final offline =
        selected == DemoScenario.loginOffline && operation == 'session/user';
    if (randomFault < 0 && !(attempt == 1 && (like || limit || offline))) {
      return;
    }
    debugPrint(
      'Harpy demo seed=$seed scenario=${selected.name} operation=$key attempt=$attempt',
    );
    if (like || randomFault == 0) {
      throw TimeoutException('Demo request timed out');
    }
    if (offline || randomFault == 1) {
      throw const SocketException('Demo connection unavailable');
    }
    final reset = DateTime.now().millisecondsSinceEpoch ~/ 1000 + 30;
    throw DemoHttpError(
      429,
      88,
      'Rate limit exceeded',
      headers: {'x-rate-limit-reset': '$reset'},
    );
  }
}
