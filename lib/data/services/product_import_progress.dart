class ProductImportProgress {
  const ProductImportProgress(this.processed, this.total, this.errors);
  final int processed;
  final int total;
  final int errors;
}

typedef ProductImportProgressCallback =
    void Function(ProductImportProgress progress);
