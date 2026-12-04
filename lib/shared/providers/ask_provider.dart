import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:silversole/core/ask/qa_bank.dart';

/// The bundled 問銀足 bank, read once from the asset. Tests override it.
final qaBankProvider = FutureProvider<QaBank>((ref) => QaBank.load());
