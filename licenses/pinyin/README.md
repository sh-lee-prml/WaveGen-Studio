# Mandarin pronunciation tables

The embedded table in `native/pinyin_data.inc` is derived from the following MIT-licensed resources. Their license notices are included in this folder.

- [pypinyin 0.55.0](https://github.com/mozillazg/python-pinyin) and the [character](https://github.com/mozillazg/pinyin-data) and [phrase](https://github.com/mozillazg/phrase-pinyin-data) dictionaries it distributes supply numbered-tone readings.
- [jieba-rs 0.11.0](https://github.com/messense/jieba-rs/tree/v0.11.0) supplies the word frequencies based on [Jieba](https://github.com/fxsjy/jieba).
- [rjieba 0.2.2](https://github.com/messense/rjieba-py/tree/v0.2.2) identifies additional phrase readings during table generation.

The C++ implementation chooses a sequence of words from their frequencies and uses precomputed pronunciations with tone changes. It looks up additional readings for complete runs of single characters. Unknown names, unusual segment boundaries and mixed scripts can differ from the Python frontend. See `tools/generate_pinyin.py` for the reproducible conversion.
