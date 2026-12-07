import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'rust_scan_engine.dart';
import 'scan_engine.dart';

/// The scan core. Tests override this with a fake.
final scanEngineProvider = Provider<ScanEngine>((ref) => const RustScanEngine());
