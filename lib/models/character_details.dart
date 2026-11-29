import 'package:aniways/models/anime_media.dart';

/// Full AniList character + optional voice actor (staff) profile bundle.
class CharacterAndStaffDetails {
  const CharacterAndStaffDetails({this.character, this.staff});

  final CharacterProfile? character;
  final StaffProfile? staff;

  factory CharacterAndStaffDetails.fromAniList(Map<String, dynamic> json) {
    final charMap = _asMap(json['Character']);
    final staffMap = _asMap(json['Staff']);
    return CharacterAndStaffDetails(
      character: charMap != null ? CharacterProfile.fromAniList(charMap) : null,
      staff: staffMap != null ? StaffProfile.fromAniList(staffMap) : null,
    );
  }
}

class CharacterProfile {
  const CharacterProfile({
    required this.id,
    required this.name,
    this.nativeName,
    this.alternatives = const [],
    this.imageUrl,
    this.description,
    this.gender,
    this.age,
    this.bloodType,
    this.dateOfBirth,
    this.favourites,
    this.appearances = const [],
  });

  final int id;
  final String name;
  final String? nativeName;
  final List<String> alternatives;
  final String? imageUrl;
  final String? description;
  final String? gender;
  final String? age;
  final String? bloodType;
  final String? dateOfBirth;
  final int? favourites;
  final List<CharacterMediaRole> appearances;

  factory CharacterProfile.fromAniList(Map<String, dynamic> json) {
    final nameMap = _asMap(json['name']);
    final alts = ((nameMap?['alternative'] as List?) ?? const [])
        .whereType<String>()
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();

    final appearances = <CharacterMediaRole>[];
    final edges = (_asMap(json['media'])?['edges'] as List?) ?? const [];
    for (final raw in edges) {
      final edge = _asMap(raw);
      final node = _asMap(edge?['node']);
      if (edge == null || node == null) continue;
      final media = AnimeMedia.fromJson(node);
      appearances.add(
        CharacterMediaRole(
          role: edge['characterRole'] as String?,
          media: media,
        ),
      );
    }

    return CharacterProfile(
      id: (json['id'] as num?)?.toInt() ?? 0,
      name: (nameMap?['full'] as String?) ?? 'Unknown',
      nativeName: nameMap?['native'] as String?,
      alternatives: alts,
      imageUrl: _asMap(json['image'])?['large'] as String?,
      description: json['description'] as String?,
      gender: json['gender'] as String?,
      age: json['age'] as String?,
      bloodType: json['bloodType'] as String?,
      dateOfBirth: _formatDob(_asMap(json['dateOfBirth'])),
      favourites: (json['favourites'] as num?)?.toInt(),
      appearances: appearances,
    );
  }
}

class CharacterMediaRole {
  const CharacterMediaRole({required this.media, this.role});

  final AnimeMedia media;
  final String? role;

  String? get roleLabel => role == null ? null : _prettyRole(role!);
}

class StaffProfile {
  const StaffProfile({
    required this.id,
    required this.name,
    this.nativeName,
    this.alternatives = const [],
    this.imageUrl,
    this.description,
    this.language,
    this.homeTown,
    this.gender,
    this.age,
    this.bloodType,
    this.dateOfBirth,
    this.yearsActive = const [],
    this.favourites,
    this.roles = const [],
  });

  final int id;
  final String name;
  final String? nativeName;
  final List<String> alternatives;
  final String? imageUrl;
  final String? description;
  final String? language;
  final String? homeTown;
  final String? gender;
  final int? age;
  final String? bloodType;
  final String? dateOfBirth;
  final List<int> yearsActive;
  final int? favourites;
  final List<StaffVoiceRole> roles;

  String? get yearsActiveLabel {
    if (yearsActive.isEmpty) return null;
    if (yearsActive.length == 1) return '${yearsActive.first}–Present';
    return '${yearsActive.first}–${yearsActive.last}';
  }

  factory StaffProfile.fromAniList(Map<String, dynamic> json) {
    final nameMap = _asMap(json['name']);
    final alts = ((nameMap?['alternative'] as List?) ?? const [])
        .whereType<String>()
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    final years = ((json['yearsActive'] as List?) ?? const [])
        .whereType<num>()
        .map((n) => n.toInt())
        .toList();

    final roles = <StaffVoiceRole>[];
    final edges =
        (_asMap(json['characterMedia'])?['edges'] as List?) ?? const [];
    for (final raw in edges) {
      final edge = _asMap(raw);
      final node = _asMap(edge?['node']);
      if (edge == null || node == null) continue;
      final media = AnimeMedia.fromJson(node);
      final chars = (edge['characters'] as List?) ?? const [];
      final charMap = chars.isEmpty ? null : _asMap(chars.first);
      final charName = _asMap(charMap?['name'])?['full'] as String?;
      roles.add(
        StaffVoiceRole(
          media: media,
          role: edge['characterRole'] as String?,
          characterId: (charMap?['id'] as num?)?.toInt(),
          characterName: charName,
          characterImageUrl: _asMap(charMap?['image'])?['large'] as String?,
        ),
      );
    }

    return StaffProfile(
      id: (json['id'] as num?)?.toInt() ?? 0,
      name: (nameMap?['full'] as String?) ?? 'Unknown',
      nativeName: nameMap?['native'] as String?,
      alternatives: alts,
      imageUrl: _asMap(json['image'])?['large'] as String?,
      description: json['description'] as String?,
      language: json['languageV2'] as String?,
      homeTown: json['homeTown'] as String?,
      gender: json['gender'] as String?,
      age: (json['age'] as num?)?.toInt(),
      bloodType: json['bloodType'] as String?,
      dateOfBirth: _formatDob(_asMap(json['dateOfBirth'])),
      yearsActive: years,
      favourites: (json['favourites'] as num?)?.toInt(),
      roles: roles,
    );
  }
}

class StaffVoiceRole {
  const StaffVoiceRole({
    required this.media,
    this.role,
    this.characterId,
    this.characterName,
    this.characterImageUrl,
  });

  final AnimeMedia media;
  final String? role;
  final int? characterId;
  final String? characterName;
  final String? characterImageUrl;

  String? get roleLabel => role == null ? null : _prettyRole(role!);
}

Map<String, dynamic>? _asMap(Object? value) =>
    value is Map ? value.cast<String, dynamic>() : null;

String? _formatDob(Map<String, dynamic>? dob) {
  if (dob == null) return null;
  final m = (dob['month'] as num?)?.toInt();
  final d = (dob['day'] as num?)?.toInt();
  final y = (dob['year'] as num?)?.toInt();
  if (m == null && d == null && y == null) return null;
  const months = [
    '',
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  final monthStr = (m != null && m >= 1 && m <= 12) ? months[m] : null;
  final parts = <String>[
    ?monthStr,
    if (d != null) '$d',
    if (y != null) '$y',
  ];
  return parts.isEmpty ? null : parts.join(' ');
}

String _prettyRole(String raw) {
  final lower = raw.toLowerCase();
  if (lower.isEmpty) return raw;
  return '${lower[0].toUpperCase()}${lower.substring(1)}';
}
