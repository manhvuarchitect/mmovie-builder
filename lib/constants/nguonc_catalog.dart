class FilterOption {
  final String label;
  final String slug;
  final FilterType type;

  const FilterOption({
    required this.label,
    required this.slug,
    required this.type,
  });
}

enum FilterType {
  latest,
  category,
  genre,
  country,
  language,
  year,
}

class NguoncCatalog {
  static const String baseUrl = 'https://phim.nguonc.com/api';

  static const FilterOption latestOption = FilterOption(
    label: 'Mới cập nhật',
    slug: 'phim-moi-cap-nhat',
    type: FilterType.latest,
  );

  static const List<FilterOption> categories = [
    FilterOption(label: 'Phim bộ', slug: 'phim-bo', type: FilterType.category),
    FilterOption(label: 'Phim lẻ', slug: 'phim-le', type: FilterType.category),
    FilterOption(label: 'TV Shows', slug: 'tv-shows', type: FilterType.category),
  ];

  static const List<FilterOption> languages = [
    FilterOption(label: 'Vietsub', slug: 'vietsub', type: FilterType.language),
    FilterOption(label: 'Thuyết minh', slug: 'thuyet-minh', type: FilterType.language),
    FilterOption(label: 'Lồng tiếng', slug: 'long-tieng', type: FilterType.language),
  ];

  static const List<FilterOption> genres = [
    FilterOption(label: 'Hành Động', slug: 'hanh-dong', type: FilterType.genre),
    FilterOption(label: 'Phiêu Lưu', slug: 'phieu-luu', type: FilterType.genre),
    FilterOption(label: 'Hoạt Hình', slug: 'hoat-hinh', type: FilterType.genre),
    FilterOption(label: 'Hài', slug: 'phim-hai', type: FilterType.genre),
    FilterOption(label: 'Hình Sự', slug: 'hinh-su', type: FilterType.genre),
    FilterOption(label: 'Tài Liệu', slug: 'tai-lieu', type: FilterType.genre),
    FilterOption(label: 'Chính Kịch', slug: 'chinh-kich', type: FilterType.genre),
    FilterOption(label: 'Gia Đình', slug: 'gia-dinh', type: FilterType.genre),
    FilterOption(label: 'Giả Tưởng', slug: 'gia-tuong', type: FilterType.genre),
    FilterOption(label: 'Lịch Sử', slug: 'lich-su', type: FilterType.genre),
    FilterOption(label: 'Kinh Dị', slug: 'kinh-di', type: FilterType.genre),
    FilterOption(label: 'Nhạc', slug: 'phim-nhac', type: FilterType.genre),
    FilterOption(label: 'Bí Ẩn', slug: 'bi-an', type: FilterType.genre),
    FilterOption(label: 'Lãng Mạn', slug: 'lang-man', type: FilterType.genre),
    FilterOption(label: 'Khoa Học Viễn Tưởng', slug: 'khoa-hoc-vien-tuong', type: FilterType.genre),
    FilterOption(label: 'Gây Cấn', slug: 'gay-can', type: FilterType.genre),
    FilterOption(label: 'Chiến Tranh', slug: 'chien-tranh', type: FilterType.genre),
    FilterOption(label: 'Tâm Lý', slug: 'tam-ly', type: FilterType.genre),
    FilterOption(label: 'Tình Cảm', slug: 'tinh-cam', type: FilterType.genre),
    FilterOption(label: 'Cổ Trang', slug: 'co-trang', type: FilterType.genre),
    FilterOption(label: 'Miền Tây', slug: 'mien-tay', type: FilterType.genre),
    FilterOption(label: 'Phim 18+', slug: 'phim-18', type: FilterType.genre),
  ];

  static const List<FilterOption> countries = [
    FilterOption(label: 'Việt Nam', slug: 'viet-nam', type: FilterType.country),
    FilterOption(label: 'Hàn Quốc', slug: 'han-quoc', type: FilterType.country),
    FilterOption(label: 'Trung Quốc', slug: 'trung-quoc', type: FilterType.country),
    FilterOption(label: 'Mỹ', slug: 'my', type: FilterType.country),
    FilterOption(label: 'Nhật Bản', slug: 'nhat-ban', type: FilterType.country),
    FilterOption(label: 'Thái Lan', slug: 'thai-lan', type: FilterType.country),
    FilterOption(label: 'Hồng Kông', slug: 'hong-kong', type: FilterType.country),
    FilterOption(label: 'Đài Loan', slug: 'dai-loan', type: FilterType.country),
    FilterOption(label: 'Anh', slug: 'anh', type: FilterType.country),
    FilterOption(label: 'Pháp', slug: 'phap', type: FilterType.country),
    FilterOption(label: 'Đức', slug: 'duc', type: FilterType.country),
    FilterOption(label: 'Ấn Độ', slug: 'an-do', type: FilterType.country),
    FilterOption(label: 'Canada', slug: 'canada', type: FilterType.country),
    FilterOption(label: 'Úc', slug: 'uc', type: FilterType.country),
    FilterOption(label: 'Tây Ban Nha', slug: 'tay-ban-nha', type: FilterType.country),
    FilterOption(label: 'Italy', slug: 'italy', type: FilterType.country),
    FilterOption(label: 'Philippines', slug: 'philippines', type: FilterType.country),
    FilterOption(label: 'Bỉ', slug: 'bi', type: FilterType.country),
    FilterOption(label: 'Brazil', slug: 'brazil', type: FilterType.country),
    FilterOption(label: 'Nga', slug: 'nga', type: FilterType.country),
  ];

  static final List<FilterOption> years = List.generate(
    12,
    (index) {
      final year = (2026 - index).toString();
      return FilterOption(label: year, slug: year, type: FilterType.year);
    },
  );
}
