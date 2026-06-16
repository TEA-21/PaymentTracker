// ignore_for_file: dangling_library_doc_comments
/// llm_inference_engine.dart
///
/// Zero-Trust Financial Telemetry System — Desktop AI Layer
/// ─────────────────────────────────────────────────────────
/// Defines the contract for any LLM inference backend that can be
/// plugged into the CategorizationAgent.
///
/// Current implementations:
///   [StubInferenceEngine]   — always returns "Uncategorized"; safe default
///                             before a real backend is wired up.
///   [KeywordInferenceEngine]— deterministic merchant-keyword mapping; useful
///                             during development and demo runs.
///
/// Planned (next phase):
///   OllamaInferenceEngine  — local Ollama REST API (e.g. gemma3/llama3)
///   OpenAiInferenceEngine  — OpenAI-compatible chat-completions endpoint

// ── Interface ─────────────────────────────────────────────────────

/// Minimal async contract for an LLM text-completion backend.
///
/// Implementors receive a fully-formed [prompt] string and must return
/// the model's raw text response.  Parsing and validation are the
/// responsibility of the caller ([CategorizationAgent]).
abstract interface class LlmInferenceEngine {
  /// Sends [prompt] to the inference backend and returns the raw
  /// completion text.
  ///
  /// Throws on hard failures (network errors, quota exceeded, etc.).
  /// Returning an empty or unrecognised string is NOT considered a throw —
  /// [CategorizationAgent] normalises those cases to "Uncategorized".
  Future<String> complete(String prompt);
}

// ── Stub implementation ───────────────────────────────────────────

/// Safe no-op engine used before the real LLM is connected.
///
/// Always returns [fixedResponse] (default: `"Uncategorized"`).
/// [latency] simulates inference time so queue / timeout code can
/// be exercised in tests without a live model.
class StubInferenceEngine implements LlmInferenceEngine {
  final String fixedResponse;
  final Duration latency;

  const StubInferenceEngine({
    this.fixedResponse = 'Uncategorized',
    this.latency = const Duration(milliseconds: 10),
  });

  @override
  Future<String> complete(String prompt) async {
    if (latency > Duration.zero) await Future<void>.delayed(latency);
    return fixedResponse;
  }
}

// ── Keyword-based deterministic implementation ────────────────────

/// Deterministic, offline categorization engine based on merchant-keyword
/// matching.  Useful during development and for demo environments where
/// a live LLM is not available.
///
/// Extracts the merchant from the structured prompt, lower-cases it, and
/// checks it against [_keywords].  Falls back to "Uncategorized".
///
/// **This is not a production replacement for an LLM** — it is a
/// lightweight substitute that makes the UI useful during early development.
class KeywordInferenceEngine implements LlmInferenceEngine {
  // Category → list of lowercase keyword substrings.
  // Checked in declaration order; first match wins.
  static const Map<String, List<String>> _keywords = {
    'Food & Dining': [
      'swiggy', 'zomato', 'dominos', 'domino', 'pizza', 'burger', 'kfc',
      'mcdonalds', "mcdonald's", 'subway', 'restaurant', 'cafe', 'bistro',
      'starbucks', 'dunkin', 'biryani', 'dhaba', 'barbeque',
    ],
    'Groceries': [
      'bigbasket', 'blinkit', 'grofers', 'zepto', 'dmart', 'd-mart',
      'reliance fresh', 'supermart', 'nature\'s basket', 'more megastore',
    ],
    'Transport': [
      'uber', 'ola', 'rapido', 'metro', 'irctc', 'railway', 'bus',
      'petrol', 'fuel', 'namma metro', 'auto', 'cab',
    ],
    'Travel': [
      'makemytrip', 'goibibo', 'cleartrip', 'yatra', 'airbnb',
      'booking.com', 'hotels.com', 'expedia', 'oyo', 'hotel', 'resort',
      'air india', 'indigo', 'spicejet', 'vistara',
    ],
    'Shopping': [
      'amazon', 'flipkart', 'myntra', 'ajio', 'nykaa', 'meesho',
      'snapdeal', 'tatacliq', 'croma', 'reliance digital', 'vijay sales',
    ],
    'Entertainment': [
      'netflix', 'spotify', 'hotstar', 'disney', 'amazon prime',
      'youtube', 'pvr', 'inox', 'bookmyshow', 'zee5', 'sonyliv',
      'apple music', 'gaana', 'jio cinema',
    ],
    'Utilities': [
      'electricity', 'bescom', 'tata power', 'adani electric',
      'bsnl', 'airtel', 'jio', 'vodafone', 'vi ', 'broadband',
      'water board', 'gas', 'piped gas', 'mahanagar gas',
    ],
    'Healthcare': [
      'apollo', 'medplus', 'practo', 'pharmeasy', 'netmeds', '1mg',
      'hospital', 'clinic', 'pharmacy', 'chemist', 'diagnostic',
      'fortis', 'manipal', 'narayana',
    ],
    'Finance & Banking': [
      'hdfc', 'sbi', 'icici', 'axis bank', 'kotak', 'yes bank',
      'paytm', 'gpay', 'google pay', 'phonepe', 'razorpay',
      'emi', 'loan', 'insurance', 'lic', 'mutual fund', 'zerodha',
    ],
  };

  const KeywordInferenceEngine();

  @override
  Future<String> complete(String prompt) async {
    // Extract the merchant line: "Merchant: {value}"
    final match = RegExp(
      r'^Merchant:\s*(.+)$',
      multiLine: true,
      caseSensitive: false,
    ).firstMatch(prompt);

    if (match == null) return 'Uncategorized';

    final merchant = match.group(1)!.trim().toLowerCase();
    if (merchant.isEmpty) return 'Uncategorized';

    for (final entry in _keywords.entries) {
      if (entry.value.any((kw) => merchant.contains(kw))) {
        return entry.key;
      }
    }
    return 'Uncategorized';
  }
}
