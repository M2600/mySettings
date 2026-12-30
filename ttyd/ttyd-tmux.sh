#!/bin/sh
# 引数なし(http://127.0.0.1:7681/):  閉じると消える使い捨てのセッション
# 引数あり(http://127.0.0.1:7681/?arg=main): その名前の、閉じても残るセッション
# タブ名の後ろを短くするため、my_ttyd.serviceは-wでこのディレクトリに移ってから起動する。
# 新しいセッションはホームから始める
cd "$HOME" || exit 1

name=$(printf '%s' "$1" | tr -cd 'A-Za-z0-9_-')

# systemdのユーザーサービスはXのログイン前に起動するため、DISPLAYを持っていない。
# xselやxdg-openが使えるよう、接続のたびに現在のデスクトップの値を取得する。
# (tmuxはアタッチ時にDISPLAYとXAUTHORITYをセッションへ取り込む)
if [ -z "$DISPLAY" ]; then
	user_env=$(systemctl --user show-environment 2>/dev/null)
	DISPLAY=$(printf '%s\n' "$user_env" | sed -n 's/^DISPLAY=//p')
	if [ -z "$XAUTHORITY" ]; then
		XAUTHORITY=$(printf '%s\n' "$user_env" | sed -n 's/^XAUTHORITY=//p')
	fi

	# systemdに登録されていなければ、動いているXのソケットから探す
	if [ -z "$DISPLAY" ]; then
		for sock in /tmp/.X11-unix/X*; do
			[ -S "$sock" ] || continue
			DISPLAY=":${sock##*/X}"
			break
		done
	fi

	if [ -n "$DISPLAY" ]; then export DISPLAY; else unset DISPLAY; fi
	if [ -n "$XAUTHORITY" ]; then export XAUTHORITY; else unset XAUTHORITY; fi
fi

# ブラウザのタブ名。シェルの待機中は「ディレクトリ名」、コマンドの実行中は「コマンド - ディレクトリ名」
# (tmuxの初期設定ではタイトルが外側のttydまで届かないため、set-titlesをonにする。
# 出力のないコマンドでもすぐ反映されるよう、status-intervalを初期値の15秒から1秒にする)
dir="#{?#{==:#{pane_current_path},$HOME},~,#{b:pane_current_path}}"
title="#{?#{==:#{pane_current_command},#{b:default-shell}},,#{pane_current_command} - }$dir"

if [ -n "$name" ]; then
	exec tmux new -A -s "$name" \; set set-titles on \; set set-titles-string "$title" \; set status-interval 1
fi

# destroy-unattachedはこのセッションだけに設定されるので、他のセッションは閉じても残る
exec tmux new -s "tmp-$$" \; set destroy-unattached on \; set set-titles on \; set set-titles-string "$title" \; set status-interval 1
