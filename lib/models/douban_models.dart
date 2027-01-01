class UserInterest {
  const UserInterest({
    required this.status,
    this.rating = 0,
    this.comment = '',
    this.tags = const [],
    this.createTime = '',
    this.subject,
  });

  /// 'wish' | 'doing' | 'done'
  final String status;
  final int rating;
  final String comment;
  final List<String> tags;
  final String createTime;
  final SubjectItem? subject;

  String get statusLabel {
    switch (status) {
      case 'wish':
        return '想看';
      case 'doing':
        return '在看';
      case 'done':
        return '看过';
      default:
        return status;
    }
  }

  Map<String, dynamic> toJson() => {
        'status': status,
        'rating': {'value': rating},
        'comment': comment,
        'tags': tags,
        'create_time': createTime,
      };

  Map<String, dynamic> toCacheJsonWithSubject() => {
        ...toJson(),
        if (subject != null) 'subject': subject!.toJson(),
      };

  factory UserInterest.fromJson(Map<String, dynamic> json) {
    final ratingMap = json['rating'];
    int ratingVal = 0;
    if (ratingMap is Map<String, dynamic>) {
      ratingVal = _toInt(ratingMap['value']);
    } else if (ratingMap is num) {
      ratingVal = ratingMap.round();
    }
    final rawTags = json['tags'];
    final tags = rawTags is List
        ? rawTags.map((e) => e.toString()).where((e) => e.isNotEmpty).toList()
        : const <String>[];
    final sub = json['subject'];
    return UserInterest(
      status: json['status']?.toString() ?? '',
      rating: ratingVal,
      comment: json['comment']?.toString() ?? '',
      tags: tags,
      createTime: json['create_time']?.toString() ?? '',
      subject: sub is Map<String, dynamic> ? SubjectItem.fromJson(sub) : null,
    );
  }
}

class HonorInfo {
  const HonorInfo({
    required this.title,
    this.rank = 0,
    this.kind = '',
    this.uri = '',
  });

  final String title;
  final int rank;
  final String kind;
  final String uri;

  Map<String, dynamic> toJson() => {
        'title': title,
        'rank': rank,
        'kind': kind,
        'uri': uri,
      };

  factory HonorInfo.fromJson(Map<String, dynamic> json) => HonorInfo(
        title: json['title']?.toString() ?? '',
        rank: _toInt(json['rank']),
        kind: json['kind']?.toString() ?? '',
        uri: json['uri']?.toString() ?? '',
      );
}

class SubjectItem {
  const SubjectItem({
    required this.id,
    required this.type,
    required this.title,
    this.originalTitle = '',
    this.coverUrl = '',
    this.largeCoverUrl = '',
    this.rating = 0.0,
    this.ratingCount = 0,
    this.nullRatingReason = '',
    this.cardSubtitle = '',
    this.year = '',
    this.pubdates = const [],
    this.releaseDate = '',
    this.countries = const [],
    this.genres = const [],
    this.durations = const [],
    this.episodesCount = 0,
    this.episodesInfo = '',
    this.intro = '',
    this.wishCount = 0,
    this.honorInfos = const [],
    this.tags = const [],
    this.headerBgColor = '',
    this.userInterest,
    this.isTv = false,
  });

  final String id;
  final String type; // 'movie' or 'tv'
  final String title;
  final String originalTitle;
  final String coverUrl;
  final String largeCoverUrl;
  final double rating;
  final int ratingCount;
  final String nullRatingReason;
  final String cardSubtitle;
  final String year;
  final List<String> pubdates;
  final String releaseDate;
  final List<String> countries;
  final List<String> genres;
  final List<String> durations;
  final int episodesCount;
  final String episodesInfo;
  final String intro;
  final int wishCount;
  final List<HonorInfo> honorInfos;
  final List<String> tags;
  final String headerBgColor;
  final UserInterest? userInterest;
  final bool isTv;

  bool get effectiveIsTv => isTv || type == 'tv';
  String get effectiveType => effectiveIsTv ? 'tv' : 'movie';

  /// Compact poster URL for small cards/grids: downgrades full-res Douban
  /// `l_ratio_poster` / `m_ratio_poster` CDN paths to `s_ratio_poster` (~75%
  /// smaller transfer & faster decode) while leaving other URLs untouched.
  String get thumbCoverUrl => toCompactDoubanPosterUrl(coverUrl);

  static String toCompactDoubanPosterUrl(String rawUrl) {
    final u = rawUrl.trim();
    if (u.isEmpty || !u.contains('doubanio.com/view/photo/')) return u;
    return u
        .replaceFirst('/view/photo/l_ratio_poster/', '/view/photo/s_ratio_poster/')
        .replaceFirst('/view/photo/m_ratio_poster/', '/view/photo/s_ratio_poster/')
        .replaceFirst('/view/photo/l/', '/view/photo/s_ratio_poster/');
  }

  String get metaSummary {
    if (countries.isNotEmpty || genres.isNotEmpty || year.isNotEmpty) {
      final parts = <String>[];
      if (countries.isNotEmpty) parts.add(countries.join(' '));
      if (genres.isNotEmpty) parts.add(genres.join(' '));
      if (pubdates.isNotEmpty) {
        parts.add(pubdates.first);
      } else if (year.isNotEmpty) {
        parts.add(year);
      }
      if (durations.isNotEmpty) {
        parts.add('片长${durations.first}');
      } else if (episodesCount > 0) {
        parts.add('共$episodesCount集');
      }
      return parts.join(' / ');
    }
    return cardSubtitle;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type,
        'title': title,
        'original_title': originalTitle,
        'pic': {'normal': coverUrl, 'large': largeCoverUrl},
        'rating': {'value': rating, 'count': ratingCount},
        'null_rating_reason': nullRatingReason,
        'card_subtitle': cardSubtitle,
        'year': year,
        'pubdate': pubdates,
        'release_date': releaseDate,
        'countries': countries,
        'genres': genres,
        'durations': durations,
        'episodes_count': episodesCount,
        'episodes_info': episodesInfo,
        'intro': intro,
        'wish_count': wishCount,
        'honor_infos': honorInfos.map((h) => h.toJson()).toList(),
        'tags': tags,
        'header_bg_color': headerBgColor,
        if (userInterest != null) 'interest': userInterest!.toJson(),
        'is_tv': isTv,
      };

  SubjectItem copyWith({UserInterest? userInterest, bool clearInterest = false}) {
    return SubjectItem(
      id: id,
      type: type,
      title: title,
      originalTitle: originalTitle,
      coverUrl: coverUrl,
      largeCoverUrl: largeCoverUrl,
      rating: rating,
      ratingCount: ratingCount,
      nullRatingReason: nullRatingReason,
      cardSubtitle: cardSubtitle,
      year: year,
      pubdates: pubdates,
      releaseDate: releaseDate,
      countries: countries,
      genres: genres,
      durations: durations,
      episodesCount: episodesCount,
      episodesInfo: episodesInfo,
      intro: intro,
      wishCount: wishCount,
      honorInfos: honorInfos,
      tags: tags,
      headerBgColor: headerBgColor,
      userInterest: clearInterest ? null : (userInterest ?? this.userInterest),
      isTv: isTv,
    );
  }

  factory SubjectItem.fromJson(Map<String, dynamic> json) {
    final target = json['target'] is Map<String, dynamic>
        ? json['target'] as Map<String, dynamic>
        : json;

    String cover = '';
    String largeCover = '';
    final pic = target['pic'];
    if (pic is Map<String, dynamic>) {
      cover = pic['normal']?.toString() ?? pic['large']?.toString() ?? '';
      largeCover = pic['large']?.toString() ?? cover;
    }
    final covObj = target['cover'];
    if (cover.isEmpty && covObj is Map<String, dynamic>) {
      cover = covObj['url']?.toString() ?? '';
      largeCover = covObj['url']?.toString() ?? cover;
    } else if (cover.isEmpty && covObj is String) {
      cover = covObj;
      largeCover = covObj;
    }
    if (cover.isEmpty) {
      cover = target['cover_url']?.toString() ?? '';
      largeCover = cover;
    }

    double ratingVal = 0.0;
    int ratingCnt = 0;
    final ratingObj = target['rating'];
    if (ratingObj is Map<String, dynamic>) {
      ratingVal = _toDouble(ratingObj['value']);
      ratingCnt = _toInt(ratingObj['count']);
    }

    final rawType = (target['type'] ?? json['target_type'] ?? 'movie').toString();
    final isTvFlag = rawType == 'tv' || target['is_tv'] == true || target['is_show'] == true;

    String bgColor = target['header_bg_color']?.toString() ?? '';
    if (bgColor.isEmpty && target['color_scheme'] is Map<String, dynamic>) {
      final cs = target['color_scheme'] as Map<String, dynamic>;
      bgColor = cs['primary_color_dark']?.toString() ??
          cs['primary_color_light']?.toString() ??
          '';
    }

    final rawHonors = target['honor_infos'];
    final honors = rawHonors is List
        ? rawHonors
            .whereType<Map<String, dynamic>>()
            .map(HonorInfo.fromJson)
            .where((h) => h.title.isNotEmpty)
            .toList()
        : const <HonorInfo>[];

    final rawTags = target['tags'];
    final tags = rawTags is List
        ? rawTags
            .map((e) => e is Map ? (e['name']?.toString() ?? '') : e.toString())
            .where((s) => s.isNotEmpty)
            .toList()
        : const <String>[];

    final interestRaw = target['interest'] ?? json['interest'];
    UserInterest? interest;
    if (interestRaw is Map<String, dynamic> &&
        (interestRaw['status']?.toString().isNotEmpty ?? false)) {
      interest = UserInterest.fromJson(interestRaw);
    } else if (target['done'] == true ||
        json['done'] == true ||
        target['has_collected'] == true) {
      interest = const UserInterest(status: 'done');
    }

    return SubjectItem(
      id: target['id']?.toString() ?? '',
      type: rawType,
      title: target['title']?.toString() ?? '',
      originalTitle: target['original_title']?.toString() ?? '',
      coverUrl: cover,
      largeCoverUrl: largeCover.isNotEmpty ? largeCover : cover,
      rating: ratingVal,
      ratingCount: ratingCnt,
      nullRatingReason: target['null_rating_reason']?.toString() ?? '',
      cardSubtitle: target['card_subtitle']?.toString() ?? '',
      year: target['year']?.toString() ?? '',
      pubdates: _toStringList(target['pubdate']),
      releaseDate: target['release_date']?.toString() ??
          target['pre_release_desc']?.toString() ??
          '',
      countries: _toStringList(target['countries']),
      genres: _toStringList(target['genres']),
      durations: _toStringList(target['durations']),
      episodesCount: _toInt(target['episodes_count']),
      episodesInfo: target['episodes_info']?.toString() ?? '',
      intro: target['intro']?.toString() ?? target['description']?.toString() ?? '',
      wishCount: _toInt(target['wish_count']),
      honorInfos: honors,
      tags: tags,
      headerBgColor: bgColor,
      userInterest: interest,
      isTv: isTvFlag,
    );
  }
}

class TypeRank {
  const TypeRank({required this.rank, required this.type});

  final double rank;
  final String type;

  String get label => '好于 ${(rank * 100).round()}% $type';
}

class RatingDetail {
  const RatingDetail({
    this.stats = const [0, 0, 0, 0, 0],
    this.doneCount = 0,
    this.wishCount = 0,
    this.doingCount = 0,
    this.typeRanks = const [],
  });

  /// 5 elements corresponding to 1-star..5-star ratios (0..1).
  final List<double> stats;
  final int doneCount;
  final int wishCount;
  final int doingCount;
  final List<TypeRank> typeRanks;

  factory RatingDetail.fromJson(Map<String, dynamic> json) {
    final rawStats = json['stats'];
    final stats = <double>[0, 0, 0, 0, 0];
    if (rawStats is List) {
      for (var i = 0; i < 5 && i < rawStats.length; i++) {
        stats[i] = _toDouble(rawStats[i]).clamp(0.0, 1.0);
      }
    }
    final rawRanks = json['type_ranks'];
    final ranks = rawRanks is List
        ? rawRanks
            .whereType<Map<String, dynamic>>()
            .map((e) => TypeRank(
                  rank: _toDouble(e['rank']),
                  type: e['type']?.toString() ?? '',
                ))
            .where((r) => r.type.isNotEmpty)
            .toList()
        : const <TypeRank>[];
    return RatingDetail(
      stats: stats,
      doneCount: _toInt(json['done_count']),
      wishCount: _toInt(json['wish_count']),
      doingCount: _toInt(json['doing_count']),
      typeRanks: ranks,
    );
  }
}

class CreditItem {
  const CreditItem({
    required this.id,
    required this.name,
    this.role = '',
    this.character = '',
    this.avatarUrl = '',
  });

  final String id;
  final String name;
  final String role;
  final String character;
  final String avatarUrl;

  factory CreditItem.fromJson(Map<String, dynamic> json) {
    String avatar = '';
    final av = json['avatar'];
    if (av is Map<String, dynamic>) {
      avatar = av['normal']?.toString() ?? av['large']?.toString() ?? '';
    } else if (av is String) {
      avatar = av;
    }
    final roles = json['roles'];
    final roleText = roles is List
        ? roles.map((e) => e.toString()).take(1).join('')
        : (json['role']?.toString() ?? '');
    var cid = json['id']?.toString() ?? '';
    if (cid.isEmpty) {
      final uri = json['uri']?.toString() ?? '';
      final m = RegExp(r'/(?:celebrity|personage)/(\d+)').firstMatch(uri);
      if (m != null) cid = m.group(1) ?? '';
    }
    return CreditItem(
      id: cid,
      name: json['name']?.toString() ?? '',
      role: roleText,
      character: json['character']?.toString() ?? '',
      avatarUrl: avatar,
    );
  }
}

class PhotoItem {
  const PhotoItem({
    required this.id,
    required this.normalUrl,
    required this.largeUrl,
  });

  final String id;
  final String normalUrl;
  final String largeUrl;

  factory PhotoItem.fromJson(Map<String, dynamic> json) {
    final img = json['image'];
    String normal = '';
    String large = '';
    if (img is Map<String, dynamic>) {
      final n = img['normal'];
      final l = img['large'];
      normal = n is Map ? (n['url']?.toString() ?? '') : (n?.toString() ?? '');
      large = l is Map ? (l['url']?.toString() ?? '') : (l?.toString() ?? '');
    }
    if (large.isEmpty) large = normal;
    return PhotoItem(
      id: json['id']?.toString() ?? '',
      normalUrl: normal,
      largeUrl: large,
    );
  }
}

class TrailerItem {
  const TrailerItem({
    required this.id,
    required this.title,
    this.coverUrl = '',
    this.videoUrl = '',
    this.runtime = '',
  });

  final String id;
  final String title;
  final String coverUrl;
  final String videoUrl;
  final String runtime;

  factory TrailerItem.fromJson(Map<String, dynamic> json) => TrailerItem(
        id: json['id']?.toString() ?? '',
        title: json['title']?.toString() ?? '预告片',
        coverUrl: json['cover_url']?.toString() ?? '',
        videoUrl: json['video_url']?.toString() ?? json['uri']?.toString() ?? '',
        runtime: json['runtime']?.toString() ?? '',
      );
}

class ShortComment {
  const ShortComment({
    required this.id,
    required this.userName,
    this.userAvatar = '',
    this.ratingValue = 0,
    this.voteCount = 0,
    this.isVoted = false,
    required this.comment,
    this.createTime = '',
    this.status = '',
  });

  final String id;
  final String userName;
  final String userAvatar;
  final int ratingValue;
  final int voteCount;
  final bool isVoted;
  final String comment;
  final String createTime;
  final String status;

  ShortComment copyWith({
    int? voteCount,
    bool? isVoted,
  }) {
    return ShortComment(
      id: id,
      userName: userName,
      userAvatar: userAvatar,
      ratingValue: ratingValue,
      voteCount: voteCount ?? this.voteCount,
      isVoted: isVoted ?? this.isVoted,
      comment: comment,
      createTime: createTime,
      status: status,
    );
  }

  factory ShortComment.fromJson(Map<String, dynamic> json) {
    final user = json['user'] is Map<String, dynamic>
        ? json['user'] as Map<String, dynamic>
        : const <String, dynamic>{};
    final rating = json['rating'];
    final ratingVal = rating is Map<String, dynamic>
        ? _toInt(rating['value'])
        : _toInt(rating);
    return ShortComment(
      id: json['id']?.toString() ?? '',
      userName: user['name']?.toString() ?? '豆友',
      userAvatar: user['avatar']?.toString() ?? '',
      ratingValue: ratingVal,
      voteCount: _toInt(json['vote_count']),
      isVoted: json['is_voted'] == true || json['voted'] == true,
      comment: json['comment']?.toString() ?? '',
      createTime: json['create_time']?.toString() ?? '',
      status: json['status']?.toString() ?? '',
    );
  }
}

class ReviewItem {
  const ReviewItem({
    required this.id,
    required this.title,
    this.abstractText = '',
    this.content = '',
    required this.userName,
    this.userAvatar = '',
    this.ratingValue = 0,
    this.usefulCount = 0,
    this.createTime = '',
  });

  final String id;
  final String title;
  final String abstractText;
  final String content;
  final String userName;
  final String userAvatar;
  final int ratingValue;
  final int usefulCount;
  final String createTime;

  factory ReviewItem.fromJson(Map<String, dynamic> json) {
    final user = json['user'] is Map<String, dynamic>
        ? json['user'] as Map<String, dynamic>
        : const <String, dynamic>{};
    final rating = json['rating'];
    final ratingVal = rating is Map<String, dynamic>
        ? _toInt(rating['value'])
        : _toInt(rating);
    return ReviewItem(
      id: json['id']?.toString() ?? '',
      title: json['title']?.toString() ?? '',
      abstractText: json['abstract']?.toString() ?? '',
      content: json['content']?.toString() ?? '',
      userName: user['name']?.toString() ?? '豆友',
      userAvatar: user['avatar']?.toString() ?? '',
      ratingValue: ratingVal,
      usefulCount: _toInt(json['useful_count']),
      createTime: json['create_time']?.toString() ?? '',
    );
  }
}

class RankBoard {
  const RankBoard({
    required this.id,
    required this.title,
    this.subtitle = '',
    this.headerBgColor = '',
    this.coverUrl = '',
    this.itemsCount = 0,
    this.previewItems = const [],
  });

  final String id;
  final String title;
  final String subtitle;
  final String headerBgColor;
  final String coverUrl;
  final int itemsCount;
  final List<SubjectItem> previewItems;

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'subtitle': subtitle,
        'header_bg_color': headerBgColor,
        'cover_url': coverUrl,
        'items_count': itemsCount,
        'preview_items': previewItems.map((e) => e.toJson()).toList(),
      };

  factory RankBoard.fromCacheJson(Map<String, dynamic> json) {
    final raw = json['preview_items'];
    final previews = raw is List
        ? raw
            .whereType<Map<String, dynamic>>()
            .map(SubjectItem.fromJson)
            .where((s) => s.title.isNotEmpty)
            .toList()
        : const <SubjectItem>[];
    return RankBoard(
      id: json['id']?.toString() ?? '',
      title: json['title']?.toString() ?? '',
      subtitle: json['subtitle']?.toString() ?? '',
      headerBgColor: json['header_bg_color']?.toString() ?? '',
      coverUrl: json['cover_url']?.toString() ?? '',
      itemsCount: _toInt(json['items_count']),
      previewItems: previews,
    );
  }

  factory RankBoard.fromSelectedCollection(Map<String, dynamic> json) {
    final rawItems = json['items'];
    final previews = rawItems is List
        ? rawItems
            .whereType<Map<String, dynamic>>()
            .map(SubjectItem.fromJson)
            .where((s) => s.title.isNotEmpty)
            .toList()
        : const <SubjectItem>[];
    String bg = '';
    final cs = json['background_color_scheme'];
    if (cs is Map<String, dynamic>) {
      bg = cs['primary_color_dark']?.toString() ??
          cs['primary_color_light']?.toString() ??
          '';
    }
    return RankBoard(
      id: json['id']?.toString() ?? '',
      title: json['name']?.toString() ?? json['title']?.toString() ?? '',
      subtitle: json['description']?.toString() ??
          json['more_description']?.toString() ??
          '',
      headerBgColor: bg,
      coverUrl: json['header_bg_image']?.toString() ??
          json['cover_url']?.toString() ??
          '',
      itemsCount: _toInt(json['total']),
      previewItems: previews,
    );
  }

  factory RankBoard.fromChartCollection(Map<String, dynamic> json) {
    return RankBoard(
      id: json['id']?.toString() ?? '',
      title: json['title']?.toString() ?? json['name']?.toString() ?? '',
      subtitle: json['description']?.toString() ??
          json['sub_title']?.toString() ??
          '豆瓣精选片单',
      headerBgColor: json['header_bg_color']?.toString() ?? '',
      coverUrl: json['cover_url']?.toString() ?? '',
      itemsCount: _toInt(json['items_count']),
      previewItems: const [],
    );
  }
}

class DoubanUser {
  const DoubanUser({
    required this.uid,
    required this.name,
    this.avatar = '',
    this.intro = '',
    this.locName = '',
    required this.cookies,
    this.ck = '',
  });

  final String uid;
  final String name;
  final String avatar;
  final String intro;
  final String locName;
  final String cookies;
  final String ck;

  DoubanUser copyWith({
    String? name,
    String? avatar,
    String? intro,
    String? locName,
    String? cookies,
    String? ck,
  }) {
    return DoubanUser(
      uid: uid,
      name: name ?? this.name,
      avatar: avatar ?? this.avatar,
      intro: intro ?? this.intro,
      locName: locName ?? this.locName,
      cookies: cookies ?? this.cookies,
      ck: ck ?? this.ck,
    );
  }
}

class CollectionPageResult {
  const CollectionPageResult({
    required this.items,
    required this.total,
    this.title = '',
    this.description = '',
  });

  final List<SubjectItem> items;
  final int total;
  final String title;
  final String description;
}

class ModulesBundle {
  const ModulesBundle({
    this.rankBoards = const [],
    this.chartBoards = const [],
  });

  final List<RankBoard> rankBoards;
  final List<RankBoard> chartBoards;
}


class CelebrityDetail {
  const CelebrityDetail({
    required this.id,
    required this.name,
    this.latinName = '',
    this.avatarUrl = '',
    this.gender = '',
    this.birthday = '',
    this.birthplace = '',
    this.constellation = '',
    this.professions = const [],
    this.intro = '',
    this.fansCount = 0,
  });

  final String id;
  final String name;
  final String latinName;
  final String avatarUrl;
  final String gender;
  final String birthday;
  final String birthplace;
  final String constellation;
  final List<String> professions;
  final String intro;
  final int fansCount;

  String get metaSummary {
    final parts = <String>[];
    if (professions.isNotEmpty) parts.add(professions.join(' / '));
    if (birthday.isNotEmpty) parts.add(birthday);
    if (birthplace.isNotEmpty) parts.add(birthplace);
    return parts.join(' · ');
  }

  factory CelebrityDetail.fromJson(Map<String, dynamic> json) {
    String avatar = json['cover_url']?.toString() ?? '';
    final av = json['avatar'];
    if (avatar.isEmpty && av is Map<String, dynamic>) {
      avatar = av['large']?.toString() ?? av['normal']?.toString() ?? '';
    } else if (avatar.isEmpty && av is String) {
      avatar = av;
    }
    final pic = json['pic'];
    if (avatar.isEmpty && pic is Map<String, dynamic>) {
      avatar = pic['large']?.toString() ?? pic['normal']?.toString() ?? '';
    }

    String birthday = json['birthday']?.toString() ?? '';
    String birthplace = json['birthplace']?.toString() ?? '';
    String gender = json['gender']?.toString() ?? '';
    String constellation = json['constellation']?.toString() ?? '';
    final extra = json['extra'];
    if (extra is Map<String, dynamic>) {
      final info = extra['info'];
      if (info is List) {
        for (final row in info) {
          if (row is List && row.length >= 2) {
            final k = row[0]?.toString() ?? '';
            final v = row[1]?.toString() ?? '';
            if (k.contains('性别') && gender.isEmpty) gender = v;
            if (k.contains('出生日期') && birthday.isEmpty) birthday = v;
            if (k.contains('出生地') && birthplace.isEmpty) birthplace = v;
            if (k.contains('星座') && constellation.isEmpty) constellation = v;
          }
        }
      }
    }

    return CelebrityDetail(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? json['title']?.toString() ?? '',
      latinName: json['latin_name']?.toString() ?? '',
      avatarUrl: avatar,
      gender: gender,
      birthday: birthday,
      birthplace: birthplace,
      constellation: constellation,
      professions: _toStringList(json['professions']),
      intro: json['intro']?.toString() ?? json['abstract']?.toString() ?? '',
      fansCount: _toInt(json['fans_count']),
    );
  }
}

class CelebrityWork {
  const CelebrityWork({
    required this.subject,
    this.roles = const [],
  });

  final SubjectItem subject;
  final List<String> roles;

  String get rolesLabel => roles.join(' / ');

  factory CelebrityWork.fromJson(Map<String, dynamic> json) {
    final subMap = json['subject'] is Map<String, dynamic>
        ? json['subject'] as Map<String, dynamic>
        : json;
    return CelebrityWork(
      subject: SubjectItem.fromJson(subMap),
      roles: _toStringList(json['roles']),
    );
  }
}

class GithubReleaseInfo {
  const GithubReleaseInfo({
    required this.tagName,
    required this.htmlUrl,
    required this.body,
  });

  final String tagName;
  final String htmlUrl;
  final String body;
}

int _toInt(dynamic v) {
  if (v is int) return v;
  if (v is num) return v.round();
  if (v is String) return int.tryParse(v) ?? double.tryParse(v)?.round() ?? 0;
  return 0;
}

double _toDouble(dynamic v) {
  if (v is double) return v;
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v) ?? 0.0;
  return 0.0;
}

List<String> _toStringList(dynamic v) {
  if (v is List) {
    return v.map((e) => e.toString()).where((s) => s.trim().isNotEmpty).toList();
  }
  return const [];
}
