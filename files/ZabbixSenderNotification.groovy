// Ansible 管理(zabbix-ansible の rundeck_zabbix_notify_plugin.yml)。このファイルを直接編集しない
// Rundeck の通知プラグイン: ジョブの開始・成功・失敗を、zabbix_sender で Zabbix に送る
//   送り先: Zabbix サーバー 192.168.200.3、ホスト raspberrypi-desktop(独自テンプレート Role-Rundeck の項目)
//     rundeck.job.event  : 開始・成功・失敗のすべて
//     rundeck.job.failed : 失敗だけ(Zabbix 側で障害にする)
//   送る値(1行): event=<start|success|failure> job=<グループ/ジョブ名> id=<実行番号> status=<状態> failed_nodes=<失敗したノード>
//   送信に失敗しても、ジョブの結果は変わらない(Rundeck のログにエラーが残るだけ)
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

    // 開始・成功・失敗で共通の処理。trigger は start / success / failure
    def handleTrigger = { String trigger, Map execution, Map config ->
        def job = execution.job ?: [:]
        def jobName = (job.group ? job.group + "/" : "") + job.name
        def value = "event=" + trigger + " job=" + jobName + " id=" + execution.id + " status=" + execution.status
        if (trigger != "start") {
            value = value + " failed_nodes=" + (execution.failedNodeListString ?: "-")
        }
        def result = sendValue.call("rundeck.job.event", value)
        if (trigger == "failure") {
            result = sendValue.call("rundeck.job.failed", value) && result
        }
        return result
    }

    onstart handleTrigger
    onsuccess handleTrigger
    onfailure handleTrigger
}
