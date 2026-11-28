import 'package:dartantic_interface/dartantic_interface.dart';

/// Supplies agent skills to an [Agent].
///
/// A skill is a folder of instructions that the model can load on demand.
/// Implementations usually inject a compact skill catalog into the system
/// prompt and provide tools that return the full instructions and resources.
///
/// The provider is queried for every request, so enabling or disabling skills
/// takes effect without recreating agents.
abstract class AgentSkillProvider {
  /// Returns the skill catalog for [agentKey], or an empty string when no
  /// skills are available.
  String buildCatalog(String? agentKey);

  /// Returns the skill-loading tools for [agentKey].
  ///
  /// Return an empty list when no skills are available. The tools are appended
  /// to the tools configured on the agent.
  List<Tool> toolsFor(String? agentKey);
}
