"""Read loaded AMS spools from an explicitly selected, paired LAN printer."""
import ipaddress
import json
import re
import ssl
import time

from paho.mqtt import client as mqtt
from PySide6.QtWidgets import QDialog, QDialogButtonBox, QFormLayout, QLabel, QLineEdit
from studio_paths import resources


def get_connection(parent, studio):
    d = QDialog(parent)
    d.setWindowTitle(parent.t("读取局域网打印机耗材","Read LAN printer filaments"))
    layout = QFormLayout(d)
    layout.addRow(QLabel(parent.t("使用打印机 LAN 模式页面上的信息。","Use the connection details shown on the printer’s LAN mode screen.")))
    fields = []
    for key,zh,en in [("ip","打印机 IP","Printer IP"),("serial","序列号","Serial number"),
                      ("model","机型（如 P1S）","Model (e.g. P1S)"),("code","LAN 访问码","LAN access code")]:
        field = QLineEdit()
        if key == "code":
            field.setEchoMode(QLineEdit.Password)
        else:
            field.setText(parent.home.setting("lan/"+key))
        layout.addRow(parent.t(zh,en),field)
        fields.append(field)
    buttons = QDialogButtonBox(QDialogButtonBox.Ok | QDialogButtonBox.Cancel)
    buttons.accepted.connect(d.accept)
    buttons.rejected.connect(d.reject)
    layout.addRow(buttons)
    if not d.exec():
        return None
    host,serial,model,code = (f.text().strip() for f in fields)
    ip = ipaddress.ip_address(host)
    if not ip.is_private or ip.is_loopback or ip.is_unspecified or not re.fullmatch("[A-Za-z0-9]{8,32}",serial) or not model or not code:
        raise ValueError(parent.t("请核对局域网地址、序列号、机型与访问码。","Check the LAN address, serial number, model and access code."))
    for key,value in zip(("ip","serial","model"),(host,serial,model)):
        parent.home.prefs.setValue("lan/"+key,value)
    ca = resources(studio)/"cert/printer.cer"
    if not ca.is_file():
        raise ValueError(parent.t("请在设置里选择 Bambu Studio，读取其打印机证书。","Select Bambu Studio in Settings to use its printer CA certificates."))
    return host,serial,model,code,ca


def read_report(host,serial,code,ca):
    tls = ssl.create_default_context(cafile=str(ca))
    # Connect by LAN IP. The printer's certificate identifies it by serial number.
    tls.check_hostname = False
    tls.verify_flags &= ~getattr(ssl, "VERIFY_X509_STRICT", 0)
    client = mqtt.Client(mqtt.CallbackAPIVersion.VERSION2, reconnect_on_failure=False)
    client.tls_set_context(tls)
    client.username_pw_set("bblp", code)
    client.connect_timeout = 5
    def verify(_, __, sock):
        cert = sock.getpeercert()
        names = {v.casefold() for k,v in cert.get("subjectAltName",()) if k=="DNS"}
        names.update(v.casefold() for group in cert.get("subject",()) for k,v in group if k=="commonName")
        if serial.casefold() not in names:
            raise ssl.SSLCertVerificationError("Printer certificate does not match the selected serial number.")
    client.on_socket_open = verify
    received = {}
    def connected(c,userdata,flags,reason,properties):
        if reason.is_failure:
            raise ConnectionError(str(reason))
        c.subscribe(f"device/{serial}/report",qos=0)
    def subscribed(c,userdata,mid,reasons,properties):
        if any(r.is_failure for r in reasons):
            raise ConnectionError("AMS status subscription denied")
        c.publish(f"device/{serial}/request",json.dumps({"pushing":{"sequence_id":"1","command":"pushall","version":1,"push_target":1}}))
    def message(c,userdata,msg):
        report = json.loads(msg.payload).get("print",{})
        ams = report.get("ams",{})
        if isinstance(ams.get("ams"),list):
            received.update(ams=ams,nozzle=report.get("nozzle_diameter","0.4"),
                            virtual=report.get("vir_slot",report.get("vt_tray",[])))
    client.on_connect,client.on_subscribe,client.on_message = connected,subscribed,message
    try:
        client.connect(host,8883,keepalive=20)
        deadline = time.monotonic()+15
        while time.monotonic()<deadline and not received:
            status=client.loop(timeout=.5)
            if status!=mqtt.MQTT_ERR_SUCCESS:
                raise ConnectionError(mqtt.error_string(status))
        if not received:
            raise TimeoutError("未收到 AMS 状态 / No AMS status received")
        return received
    finally:
        client.disconnect()
