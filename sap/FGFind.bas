Attribute VB_Name = "FGFind"
Option Explicit
'==============================================================================
' FG_Find : รับ Grade/Color จากปุ่ม "หาใน SAP" ในระบบคลัง RM/FG แล้วกรอกใน SAP
'   ใช้กับไฟล์ SAP GUI Scripting Template (ใช้ Attach_Session ของ template)
'   1. Import ไฟล์นี้: VBA editor (Alt+F11) > File > Import File... > FGFind.bas
'   2. ใน ThisWorkbook > Workbook_Open เพิ่มบรรทัด:   Call FGFind.FGFind_Setup
'   3. เปิด SAP และ login ไว้ > กดปุ่ม "หาใน SAP" ในเว็บ > กลับมา Excel กด Ctrl+Shift+F
'   สคริปต์ไม่กด Save ให้ : เลือก Lot / Packing แล้ว Save เองทุกครั้ง
'==============================================================================

Public Sub FGFind_Setup()
    Application.OnKey "^+F", "FGFind.FGFind_FromClipboard"   ' Ctrl+Shift+F
End Sub

' อ่าน clipboard: FGFIND <tab> GRADE <tab> COLOR <tab> QTY <tab> UNIT <tab> LOT <tab> DOC
Private Function ReadClip() As String
    Dim d As Object
    On Error Resume Next
    Set d = GetObject("new:{1C3B4210-F441-11CE-B9EA-00AA006B1A69}")
    d.GetFromClipboard
    ReadClip = d.GetText
End Function

Public Sub FGFind_FromClipboard()
    Dim t As Variant, sGrade As String, sColor As String, sQty As String, sUnit As String, sLot As String, sDoc As String
    t = Split(Trim(Replace(Replace(ReadClip(), vbCr, ""), vbLf, "")), vbTab)
    If UBound(t) < 2 Then GoTo NotFound
    If UCase(t(0)) <> "FGFIND" Then GoTo NotFound
    sGrade = t(1): sColor = t(2)
    If UBound(t) >= 3 Then sQty = t(3)
    If UBound(t) >= 4 Then sUnit = t(4)
    If UBound(t) >= 5 Then sLot = t(5)          ' ว่าง = Any Lot
    If UBound(t) >= 6 Then sDoc = t(6)

    W_System = Sheet3.Range("b2").Value        ' ชื่อระบบ+client จากชีต Config เหมือนงานอื่น
    g_err = False
    If Not Attach_Session Then Exit Sub

    On Error GoTo Failed
    session.FindById("wnd[0]").Maximize
    '======== วางสคริปต์ที่อัดจาก SAP ตรงนี้ (เฉพาะบรรทัด session.) ==========
    ' แทนค่าที่อัดไว้ด้วยตัวแปร:  sGrade  sColor  sQty  sLot
    ' ตัวอย่างรูปแบบ (ชื่อ Transaction และ ID ช่องต้องมาจากสคริปต์ที่อัดจริง):
    '   session.FindById("wnd[0]/tbar[0]/okcd").text = "/N<TCODE>"
    '   session.FindById("wnd[0]").SendVKey 0
    '   session.FindById("wnd[0]/usr/<ช่อง Grade>").text = sGrade
    '   session.FindById("wnd[0]/usr/<ช่อง Color>").text = sColor
    '   session.FindById("wnd[0]/tbar[1]/btn[8]").Press      ' ค้นหา
    MsgBox "ยังไม่ได้ใส่สคริปต์ SAP ในโมดูล FGFind" & vbCrLf & _
           "ข้อมูลที่ได้รับ: " & sGrade & " " & sColor & " " & sQty & " " & sUnit & _
           IIf(sLot = "", " (Any Lot)", " Lot " & sLot), vbInformation, "FG_Find"
    '======== จบส่วนสคริปต์ : หยุดตรงนี้ ให้คนเลือก Lot / Packing แล้ว Save เอง =======
    AppActivate session.ActiveWindow.Text
    Exit Sub

NotFound:
    MsgBox "ไม่พบข้อมูลจากระบบคลัง RM/FG" & vbCrLf & "กดปุ่ม ""หาใน SAP"" ในหน้าเบิกจาก SAP ก่อน แล้วกด Ctrl+Shift+F", vbExclamation, "FG_Find"
    Exit Sub
Failed:
    MsgBox "SAP ทำงานไม่สำเร็จ: " & Err.Description, vbExclamation, "FG_Find"
End Sub
