import 'package:dartantic_interface/dartantic_interface.dart';

/// Supplies persistent agent memory to an [Agent].
///
/// Memory is Markdown content that survives sessions. Unlike skills, memory is
/// injected into the system prompt on every request so the model can use it
/// without an extra tool call.
///
/// The provider is queried for every request, so memory changes take effect
/// without recreating agents.
abstract class AgentMemoryProvider {
  /// Returns the memory instructions and content for [agentKey].
  String buildInstructions(String? agentKey);

  /// Returns the tools that read, save and delete memory for [agentKey].
  List<Tool> toolsFor(String? agentKey);
}
