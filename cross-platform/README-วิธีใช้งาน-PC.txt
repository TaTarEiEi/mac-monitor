MacMonitor Cross-Platform (Beta v0.9) - สำหรับ Windows PC / Notebook
====================================================================

วิธีใช้งาน:
1. แตกไฟล์ MacMonitor-Beta-PC.zip ออกเป็นโฟลเดอร์
2. ตรวจสอบว่าเครื่องมี Python 3 ติดตั้งไว้ (โหลดได้ที่ https://www.python.org/downloads/ โดยติ๊ก "Add Python to PATH" ตอนติดตั้ง)
3. ดับเบิลคลิกไฟล์ `run-windows.bat`
   - โปรแกรมจะติดตั้ง `psutil` ให้อัตโนมัติในครั้งแรก และเปิดหน้า Dashboard ในเบราว์เซอร์ที่ http://127.0.0.1:8765 ทันที

หรือรันผ่าน Command Prompt / PowerShell:
  pip install -r requirements.txt
  python monitor.py
