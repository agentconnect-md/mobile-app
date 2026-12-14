import '../../core/api/artifact_sharing.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/format.dart';

/// A scope id alone never authorizes showing or looking up a channel name.
String? artifactConversationName(ArtifactConversation? conversation) {
  final name = conversation?.displayName?.trim();
  if (name == null || name.isEmpty) return null;
  final channel = conversation?.provider == 'slack' || conversation?.provider == 'discord';
  return channel && !name.startsWith('#') && !name.startsWith('@') ? '#$name' : name;
}

/// The viewer and the panel both use the effective scope and tier supplied by the server.
String artifactAccessLabel(AppLocalizations l, GeneralAccessTier tier, ArtifactConversation? conversation, String? org) {
  switch (tier) {
    case GeneralAccessTier.restricted:
      return l.sharePanelTierRestricted;
    case GeneralAccessTier.conversation:
      final name = artifactConversationName(conversation);
      if (name != null) return l.sharePanelNamedConversation(name);
      final provider = conversation?.provider ?? '';
      if (provider.isEmpty) return l.sharePanelUnnamedConversation;
      final platform = sourceName(l, provider);
      return l.sharePanelTierConversation(platform.isEmpty ? provider : platform);
    case GeneralAccessTier.organization:
      return l.sharePanelTierOrganization(org == null || org.isEmpty ? l.shareYourOrg : org);
    case GeneralAccessTier.link:
      return l.sharePanelTierLink;
  }
}
