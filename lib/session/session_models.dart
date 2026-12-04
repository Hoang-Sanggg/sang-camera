/// Trạng thái lưu trữ của một ảnh.
enum PhotoAvailability {
  /// Chỉ có trên thẻ máy ảnh — chưa tải gì về thiết bị.
  cameraOnly('Chỉ có trên thẻ máy ảnh'),

  /// Đã có ảnh XEM TRƯỚC trên thiết bị. Không phải bản gốc, không dùng làm sao lưu.
  previewLocal('Ảnh xem trước (không phải bản gốc)'),

  /// Đã tải bản gốc JPEG về thiết bị.
  originalLocal('Đã lưu bản gốc JPEG');

  const PhotoAvailability(this.label);
  final String label;
}

class PhotoItem {
  PhotoItem({
    required this.id,
    required this.contentPath,
    required this.fileName,
    required this.storage,
    required this.folder,
    required this.detectedAt,
    this.previewFile,
    this.originalFile,
    this.favorite = false,
    this.selected = false,
    this.previewError,
    this.savedToGallery = false,
    this.sourcePath,
  });

  final String id;

  /// Đường dẫn CCAPI trên thẻ, ví dụ /ccapi/ver110/contents/sd1/100CANON/IMG_0001.JPG
  final String contentPath;

  /// Tên tệp gốc đúng như trên thẻ — dùng đối chiếu Lightroom.
  final String fileName;
  final String storage;
  final String folder;
  final DateTime detectedAt;

  /// Tên tệp tương đối trong thư mục buổi chụp.
  String? previewFile;
  String? originalFile;
  bool favorite;
  bool selected;
  String? previewError;
  bool savedToGallery;

  /// Đường dẫn tệp gốc trên máy tính khi ảnh nhận qua thư mục (USB/EOS Utility).
  final String? sourcePath;

  bool get fromFolder => sourcePath != null;

  String get dedupeKey => '$storage/$folder/$fileName';

  PhotoAvailability get availability {
    if (originalFile != null) return PhotoAvailability.originalLocal;
    if (previewFile != null) return PhotoAvailability.previewLocal;
    return PhotoAvailability.cameraOnly;
  }

  bool get isJpeg {
    final f = fileName.toUpperCase();
    return f.endsWith('.JPG') || f.endsWith('.JPEG');
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'contentPath': contentPath,
        'fileName': fileName,
        'storage': storage,
        'folder': folder,
        'detectedAt': detectedAt.toIso8601String(),
        'previewFile': previewFile,
        'originalFile': originalFile,
        'favorite': favorite,
        'selected': selected,
        'previewError': previewError,
        'savedToGallery': savedToGallery,
        'sourcePath': sourcePath,
      };

  static PhotoItem fromJson(Map<String, dynamic> j) => PhotoItem(
        id: j['id'] as String,
        contentPath: j['contentPath'] as String,
        fileName: j['fileName'] as String,
        storage: (j['storage'] ?? '') as String,
        folder: (j['folder'] ?? '') as String,
        detectedAt: DateTime.tryParse((j['detectedAt'] ?? '') as String) ?? DateTime.now(),
        previewFile: j['previewFile'] as String?,
        originalFile: j['originalFile'] as String?,
        favorite: j['favorite'] == true,
        selected: j['selected'] == true,
        previewError: j['previewError'] as String?,
        savedToGallery: j['savedToGallery'] == true,
        sourcePath: j['sourcePath'] as String?,
      );
}

class ShootSession {
  ShootSession({
    required this.id,
    required this.clientName,
    required this.shootDate,
    required this.createdAt,
    this.notes = '',
    List<PhotoItem>? photos,
  }) : photos = photos ?? <PhotoItem>[];

  final String id;
  String clientName;
  DateTime shootDate;
  String notes;
  final DateTime createdAt;
  final List<PhotoItem> photos;

  int get selectedCount => photos.where((p) => p.selected).length;
  int get favoriteCount => photos.where((p) => p.favorite).length;

  bool containsKey(String dedupeKey) => photos.any((p) => p.dedupeKey == dedupeKey);

  Map<String, dynamic> toJson() => {
        'schema': 1,
        'id': id,
        'clientName': clientName,
        'shootDate': shootDate.toIso8601String(),
        'createdAt': createdAt.toIso8601String(),
        'notes': notes,
        'photos': photos.map((p) => p.toJson()).toList(),
      };

  static ShootSession fromJson(Map<String, dynamic> j) => ShootSession(
        id: j['id'] as String,
        clientName: (j['clientName'] ?? '') as String,
        shootDate: DateTime.tryParse((j['shootDate'] ?? '') as String) ?? DateTime.now(),
        createdAt: DateTime.tryParse((j['createdAt'] ?? '') as String) ?? DateTime.now(),
        notes: (j['notes'] ?? '') as String,
        photos: ((j['photos'] as List?) ?? const [])
            .whereType<Map>()
            .map((m) => PhotoItem.fromJson(Map<String, dynamic>.from(m)))
            .toList(),
      );
}
