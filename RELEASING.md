# CPAN に上げる手順

配布物は ExtUtils::MakeMaker で作る（追加の道具は要らない）。

## 1. 上げる前に

- `lib/Pono.pm` の `$VERSION` と、`Changes` のいちばん上の版と日付を合わせる
- 変更をコミットしておく

## 2. 配布物を作る

```sh
perlbrew use perl-5.42.0
export PERL5LIB=$PWD/local/lib/perl5     # Router::Boom を local/ に入れている場合
perl Makefile.PL
make manifest      # MANIFEST を作り直す（local/ などは MANIFEST.SKIP で外れる）
make disttest      # 配布物を展開して、その中でテストを走らせる
make dist          # Pono-<版>.tar.gz ができる
```

`tar tzf Pono-<版>.tar.gz` で中身を見て、余計なファイルが入っていないことを確かめる。

## 3. 上げる

https://pause.perl.org/ にログイン → 「Upload a file to CPAN」 → `Pono-<版>.tar.gz` を選ぶ。

- 数分で「PAUSE indexer report」のメールが届く。`Status: OK` なら登録されている
- `cpanm Pono` で入るようになるまで、初めての名前は数十分から数時間かかることがある
- 確認: `cpanm --info Pono`

## 4. 後片付け

```sh
make realclean
rm -f Pono-*.tar.gz MANIFEST MANIFEST.bak
git tag v<版> && git push --tags
```

同じ版の番号では上げ直せない。直すときは版を上げる（0.01 → 0.02）。
