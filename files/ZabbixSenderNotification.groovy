// Ansible 管理(zabbix-ansible の rundeck_zabbix_notify_plugin.yml)。このファイルを直接編集しない
// Rundeck の通知プラグイン: ジョブの開始・成功・失敗を、zabbix_sender で Zabbix に送る
//   送り先: Zabbix サーバー 192.168.200.3、ホスト raspberrypi-desktop(独自テンプレート Role-Rundeck の項目)
//     rundeck.job.event  : 開始・成功・失敗のすべて
//     rundeck.job.failed : 失敗だけ(Zabbix 側で障害にする)
//   送る値(1行): event=<start|success|failure> job=<グループ/ジョブ名> id=<実行番号> status=<状態> failed_nodes=<失敗したノード>
//   送信に失敗しても、ジョブの結果は変わらない(Rundeck のログにエラーが残るだけ)
//   送り直し(2026-12-31 に追加): 送る値は、発生時刻と一緒に spoolFile に1行ずつ追記してから、たまっている行を古い順にまとめて送る
//     (zabbix_sender -T -N -i。Zabbix には発生時刻で記録される)。送れたらファイルを空にする。
//     送れなかったとき(Zabbix サーバーの再起動中など)は行を残し、30 秒おきに 20 回(10 分)まで送り直す。
//     それでも送れなければ、次の通知のときに一緒に送る。送り直しは別のスレッドで行い、ジョブの終了を待たせない
//     (Rundeck は通知をジョブの処理と同じ流れで呼ぶため、この中で待つとジョブの終了が遅れる)。
//     ファイルに書けないなどの異常のときは、変更前と同じく、その場で1回だけ送る
import com.dtolabs.rundeck.plugins.notification.NotificationPlugin

rundeckPlugin(NotificationPlugin) {
    title = "Zabbix sender"
    description = "Sends job start/success/failure to Zabbix with zabbix_sender"

    def senderCommand = "/usr/bin/zabbix_sender"
    def zabbixServer = "192.168.200.3"
    def zabbixHost = "raspberrypi-desktop"

    // zabbix_sender で値を1件送る。終了コードが 0 なら true
    def sendValue = { String key, String value ->
        def command = [senderCommand, "-z", zabbixServer, "-s", zabbixHost, "-k", key, "-o", value]
        def out = new StringBuilder()
        def err = new StringBuilder()
        def proc = command.execute()
        proc.waitForProcessOutput(out, err)
        if (proc.exitValue() != 0) {
            System.err.println("ZabbixSenderNotification: zabbix_sender failed (exit " + proc.exitValue() + ") key=" + key + " value=" + value + " " + out + " " + err)
            return false
        }
        return true
    }

    // 送り直し用の設定
    def spoolFile = new File("/var/lib/rundeck/zabbix_sender_notification.spool")
    def lockName = "ZabbixSenderNotification.spool.lock".intern()       // Rundeck 全体で1つの排他(追記・送信・送り直しを同時に行わない)
    def retryFlag = "ZabbixSenderNotification.retryRunning"             // 送り直しのスレッドが動いている間だけ "1"
    def lastStampKey = "ZabbixSenderNotification.lastStampMs"           // 最後に付けた時刻(ミリ秒)。時刻を必ず増える順にする
    def retryIntervalMs = 30000L
    def retryCount = 20
    def spoolMaxLines = 2000

    // zabbix_sender の入力ファイル用に、値を二重引用符で囲む(\ と " は \ を付ける。改行は空白にする)
    def quote = { String s ->
        return '"' + s.replace("\\", "\\\\").replace('"', '\\"').replace("\r", " ").replace("\n", " ") + '"'
    }

    // たまっている行を古い順にまとめて送る。送れたら(終了コード 0 または 2)ファイルを空にして true。排他の中から呼ぶ
    //   終了コード 2 は「届いたが、Zabbix が受け付けなかった値がある」。残しても次も同じ結果になるため、残さない
    def drainSpool = { ->
        if (!spoolFile.exists() || spoolFile.length() == 0L) {
            return true
        }
        def command = [senderCommand, "-z", zabbixServer, "-T", "-N", "-i", spoolFile.getPath()]
        def out = new StringBuilder()
        def err = new StringBuilder()
        def proc = command.execute()
        proc.waitForProcessOutput(out, err)
        def rc = proc.exitValue()
        if (rc == 0 || rc == 2) {
            if (rc == 2) {
                System.err.println("ZabbixSenderNotification: zabbix_sender exit 2 (some values were not processed) " + out + " " + err)
            }
            spoolFile.setText("", "UTF-8")
            return true
        }
        System.err.println("ZabbixSenderNotification: zabbix_sender failed (exit " + rc + "), values are kept in " + spoolFile.getPath() + " " + out + " " + err)
        return false
    }

    // 送り直しのスレッドを1つだけ動かす。排他の中から呼ぶ
    def startRetry = { ->
        if (System.getProperty(retryFlag) == "1") {
            return
        }
        System.setProperty(retryFlag, "1")
        Thread.startDaemon("ZabbixSenderNotification-retry") {
            try {
                for (int n = 0; n < retryCount; n++) {
                    Thread.sleep(retryIntervalMs)
                    boolean done = false
                    synchronized (lockName) {
                        done = drainSpool.call()
                    }
                    if (done) {
                        break
                    }
                }
            } catch (Throwable t) {
                System.err.println("ZabbixSenderNotification: retry thread error " + t)
            } finally {
                System.clearProperty(retryFlag)
            }
        }
    }

    // 開始・成功・失敗で共通の処理。trigger は start / success / failure
    def handleTrigger = { String trigger, Map execution, Map config ->
        def job = execution.job ?: [:]
        def jobName = (job.group ? job.group + "/" : "") + job.name
        def value = "event=" + trigger + " job=" + jobName + " id=" + execution.id + " status=" + execution.status
        if (trigger != "start") {
            value = value + " failed_nodes=" + (execution.failedNodeListString ?: "-")
        }
        def keys = ["rundeck.job.event"]
        if (trigger == "failure") {
            keys << "rundeck.job.failed"
        }
        try {
            boolean sent = false
            synchronized (lockName) {
                long ms = System.currentTimeMillis()
                long last = Long.getLong(lastStampKey, 0L)
                if (ms <= last) {
                    ms = last + 1L
                }
                System.setProperty(lastStampKey, String.valueOf(ms))
                def stamp = (ms.intdiv(1000L)) + " " + ((ms % 1000L) * 1000000L)
                def text = new StringBuilder()
                keys.each { k ->
                    text.append(quote.call(zabbixHost)).append(" ").append(k).append(" ").append(stamp).append(" ").append(quote.call(value)).append("\n")
                }
                spoolFile.append(text.toString(), "UTF-8")
                def lines = spoolFile.readLines("UTF-8")
                if (lines.size() > spoolMaxLines) {
                    spoolFile.setText(lines[(lines.size() - spoolMaxLines)..-1].join("\n") + "\n", "UTF-8")
                }
                sent = drainSpool.call()
                if (!sent) {
                    startRetry.call()
                }
            }
            return sent
        } catch (Throwable t) {
            // ファイルに書けないなどの異常。変更前と同じく、その場で1回だけ送る
            System.err.println("ZabbixSenderNotification: spool error, sending directly " + t)
            def result = true
            keys.each { k ->
                result = sendValue.call(k, value) && result
            }
            return result
        }
    }

    onstart handleTrigger
    onsuccess handleTrigger
    onfailure handleTrigger
}
