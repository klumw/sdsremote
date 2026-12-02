/// Scope folder that contains skills available to every agent.
const String globalSkillScope = 'global';

/// Stable agent keys used as skill scope folders.
///
/// Each key matches the `agentKey` passed to the dartantic [Agent] and names a
/// folder below the skill root. Keep this list in sync with the agent classes.
const List<String> skillAgentKeys = <String>[
  'frontend_agent',
  'instrument_agent',
  'search_agent',
  'planner_agent',
  'waveform_agent',
  'waveform_designer_agent',
  'audio_agent',
  'digital_agent',
  'digital_panel_agent',
  'control_panel_agent',
  'macro_agent',
  'help_agent',
  'calculator_agent',
  'spec_analyst_agent',
  'scope_analyst_agent',
];

/// Display labels for agent keys whose human-readable name differs from the
/// title-case form derived from the folder name.
const Map<String, String> _skillScopeLabels = <String, String>{
  'frontend_agent': 'Knowledge Agent',
  'audio_agent': 'Audio Signal Agent',
  'digital_agent': 'Digital Signal Agent',
  'control_panel_agent': 'Control Agent',
};

/// Human-readable label of a skill scope.
///
/// `global` stays `Global`, keys in [_skillScopeLabels] use their configured
/// name, and other agent keys such as `waveform_agent` become
/// `Waveform Agent`.
String skillScopeLabel(String scope) {
  if (scope == globalSkillScope) return 'Global';
  final configured = _skillScopeLabels[scope];
  if (configured != null) return configured;
  return scope
      .split('_')
      .map(
        (part) => part.isEmpty
            ? part
            : '${part[0].toUpperCase()}${part.substring(1)}',
      )
      .join(' ');
}

/// Where a loaded skill came from.
enum SkillSource {
  /// Shipped with the application under `assets/skills/`.
  bundled,

  /// Loaded from the user's skills directory.
  user,
}

/// One agent skill loaded from a `SKILL.md` file.
class Skill {
  const Skill({
    required this.id,
    required this.scope,
    required this.source,
    required this.name,
    required this.description,
    required this.body,
    required this.location,
    this.allowedTools = const <String>[],
    this.resources = const <String, String>{},
  });

  /// Folder name of the skill, unique within [scope].
  final String id;

  /// `global` or an agent key from [skillAgentKeys].
  final String scope;

  /// Whether the skill was bundled with the app or supplied by the user.
  final SkillSource source;

  /// Display name from the frontmatter, or [id] when it is omitted.
  final String name;

  /// Short description used in the skill catalog.
  final String description;

  /// Full Markdown instructions returned by the `load_skill` tool.
  final String body;

  /// Optional tool names the skill expects, taken from `allowed-tools`.
  ///
  /// The value is advisory; the app does not restrict tools per skill.
  final List<String> allowedTools;

  /// Text resources keyed by their path relative to the skill folder.
  final Map<String, String> resources;

  /// Human-readable origin for diagnostics and the settings dialog.
  final String location;

  /// Unique key across scopes, used to persist the enabled state.
  String get key => '$scope/$id';

  /// Whether this skill is available to every agent.
  bool get isGlobal => scope == globalSkillScope;

  /// Label shown in the settings dialog.
  String get sourceLabel => source == SkillSource.bundled ? 'Bundled' : 'User';
}
