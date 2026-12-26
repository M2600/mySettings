# Ardour トラブルシューティング (Arch Linux)

Arch Linux + Ardour 9 でDTM環境を作ったときに出た問題と対処のメモ。

## 1. memlock の警告が出る
### 症状
Ardour起動時に、メモリをロックできる量 (memlock) が制限されているという警告が出る。
音は出るが、リアルタイム処理が不安定になることがある。

### 対処
1. 自分が`audio`グループに入っているか確認する。
```sh
groups
```
入っていなければ追加する。
```sh
sudo usermod -aG audio $USER
```

2. `/etc/security/limits.d/audio.conf` を作る (既にあれば中身を確認する)。
```
@audio   -  rtprio     95
@audio   -  memlock    unlimited
```

3. 一度ログアウトしてログインし直す (再起動でもOK)。

4. 確認。`unlimited`になっていれば完了。
```sh
ulimit -l
```

> `realtime-privileges` パッケージ (`realtime`グループ) を使う方法もある。


## 2. AUR の mtpdk (MT Power Drum Kit) がチェックサムエラーでビルドできない
### 症状
`yay -S mtpdk` でダウンロードは成功するが、sha256の検証で失敗する。

### 原因
配布元がzipの中身を **2.1.5.3** に更新したのに、AURのPKGBUILDが古い2.1.5.1のチェックサムのままになっている。
AURのメンテナが更新するまでは、手元でPKGBUILDを直してビルドする。

### 対処
1. 新しいハッシュを確認する。
```sh
cd ~/.cache/yay/mtpdk
sha256sum MTPDK-2.1.5.3-VST3-64bit-Linux-FULL.zip
```

2. `PKGBUILD` を2か所直す。
- `pkgver=2.1.5.1` → `pkgver=2.1.5.3`
- `sha256sums` の **1つ目** を上で表示されたハッシュに置き換える (2つ目のEULAはそのまま)

`pacman-contrib` の `updpkgsums` を使えば、ハッシュの書き換えを自動でやってくれる。
```sh
updpkgsums
```

3. ビルドしてインストールする。
```sh
makepkg -si
```

4. Ardourのプラグインマネージャーで再スキャンすると、「MT-PowerDrumKit」がVST3として出てくる。

> `--skipchecksums` でも通るが、ハッシュを確認したうえで書き換えるほうが安全。


## 3. drumkv1 などの Qt6 製 LV2 プラグインを挿すと Ardour が落ちる
### 症状
drumkv1 をトラックに挿すと必ずArdourが落ちる (固まる)。
ログに次のようなエラーが大量に出る。
```
cannot register existing type 'GtkWidget'
```

### 原因
drumkv1 は Qt6 製のLV2プラグインで、Ardourのプロセス内で動く。
XFCEなどの環境では、Qt6が見た目を合わせるためにGTK3のテーマプラグイン (`libqgtk3`) を読み込む。
ところがArdourはGTK2ベースなので、同じプロセスにGTK2とGTK3が両方入り、GTKの型登録が衝突して止まる。

synthv1 / samplv1 / padthv1 など同じ作者のQt6製プラグインも同じ原因で落ちる。

### 対処
Qtのプラットフォームテーマを`generic`にしてArdourを起動する。
```sh
QT_QPA_PLATFORMTHEME=generic ardour9
```

メニューから起動したときにも効かせるには、デスクトップファイルをコピーして`Exec`に環境変数を付ける。
```sh
ls /usr/share/applications | grep -i ardour   # ファイル名を確認
cp /usr/share/applications/ardour9.desktop ~/.local/share/applications/
vim ~/.local/share/applications/ardour9.desktop
```
```
Exec=env QT_QPA_PLATFORMTHEME=generic ardour9 %f
```
(元の`Exec`行の引数に合わせること)

Ardourだけに効くので、ほかのQtアプリの見た目は変わらない。
代償はプラグインのGUIがGTK風ではなくQt標準の見た目になることくらい。
