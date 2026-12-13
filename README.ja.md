# ScanWorkshop

[English](README.en.md) · [简体中文](README.md) · **日本語** · **[作品集](https://crazysop.github.io/projects/scanworkshop/?lang=ja)**

<a href="https://crazysop.github.io/projects/scanworkshop/?lang=ja"><img align="right" src=".github/rootseeker.png" width="80" alt="ScanWorkshop"></a>

`非商用ソース公開` · Rust · Flutter · PP-OCRv5

**撮影した書類の傾きを補正し、文字検索できる PDF を作成します。**

ビルド前に OCR モデルを取得します。認識処理は端末内で完結し、商用利用には別途許諾が必要です。

> v0.1.0 以前では画像や非表示テキストに切り取った部分が残る場合があります。切り抜きは墨消しの代わりになりません。

[書き出しの注意](docs/security/advisory-2026-001-crop-text-layer.md) · [OCR モデル](app/assets/models/ppocrv5/README.md)

## ソースから準備する

Flutter、Rust、Python 3 と対象 OS のビルド環境が必要です。最初のコマンドはモデル取得のためネットワークを使用します。

```sh
python tools/fetch_models.py --dest app/assets/models/ppocrv5
cd app
flutter pub get
```

準備後は [OS 別のビルド手順](README.en.md)を参照してください。OCR の実行にネット接続は不要です。

## 紙の書類を検索可能にする

1. スマートフォンで撮影するか、画像を読み込みます。
2. 四隅を用紙に合わせ、傾きとページ順を確認します。
3. 端末内で文字認識を実行し、検索可能な PDF として書き出します。

認識対象は日本語、英語、中国語（簡体字・繁体字）です。仕上がりを確認する際は、画面の画像だけでなく PDF からコピーしたテキストも確認してください。

[機能一覧](docs/product/feature-matrix.md) · [ライセンス](LICENSE)

---

[← RootSeeker · すべての作品](https://github.com/xialuyu5-oss/xialuyu5-oss/blob/main/README.ja.md)
