Attribute VB_Name = "FGFind"
Option Explicit
'==============================================================================
' FG_Find : รับรายการจากปุ่ม "หาใน SAP" ในระบบคลัง RM/FG แล้วค้นใน SAP ให้
'   ใช้กับไฟล์ SAP GUI Scripting Template (ใช้ Attach_Session ของ template)
'
'   ติดตั้ง
'   1. VBA editor (Alt+F11) > File > Import File... > FGFind.bas
'   2. ใน ThisWorkbook > Workbook_Open เพิ่มบรรทัด:   Call FGFind.FGFind_Setup
'
'   ใช้งาน
'   - ปุ่ม "หาใน SAP" (บรรทัดเดียว)  > Ctrl+Shift+F : เปิดหน้าค้นหาใน SAP ให้ เลือก Lot/Packing เอง
'   - ปุ่ม "หาใน SAP ทั้งหมด"       > Ctrl+Shift+F : ค้นทุกบรรทัด เลือก Lot/Packing ให้ สรุปในชีต FG_Find
'     ตรวจชีต FG_Find (คอลัมน์ "เบิก" = Y คือจะเบิก) > Ctrl+Shift+G : กรอกรายการเบิกใน SAP
'   สคริปต์ไม่กด Save ให้ : ตรวจใน SAP แล้วกด Save เองทุกครั้ง
'
'   ยังไม่ได้ใส่สคริปต์ SAP (SAP_READY = False) : ทดลองได้ด้วยชีต FG_Test แทนข้อมูลจาก SAP
'==============================================================================

'---------------- ตั้งค่า ----------------
Private Const SAP_READY As Boolean = False   ' True เมื่อใส่สคริปต์ SAP ครบ 4 ส่วนด้านล่างแล้ว
Private Const ALLOW_OVER As Boolean = False  ' True = เศษที่ไม่ครบถุง ให้หยิบถุงเล็กสุดที่พอ (เบิกเกินได้)
Private Const OUT_SHEET As String = "FG_Find"
Private Const TEST_SHEET As String = "FG_Test"

Private Type StockRec
    Lot As String
    Pack As Double      ' Packing : kg ต่อถุง (0 = ไม่ทราบ)
    Avail As Double     ' kg คงเหลือใน SAP
    DateIn As Date      ' วันที่ผลิต/รับเข้า ใช้เรียง Lot เก่าก่อน
    Used As Double      ' kg ที่เลือกเบิก
End Type

Public Sub FGFind_Setup()
    Application.OnKey "^+F", "FGFind.FGFind_FromClipboard"   ' Ctrl+Shift+F
    Application.OnKey "^+G", "FGFind.FGFind_Confirm"         ' Ctrl+Shift+G
End Sub

Private Function ReadClip() As String
    Dim d As Object
    On Error Resume Next
    Set d = GetObject("new:{1C3B4210-F441-11CE-B9EA-00AA006B1A69}")
    d.GetFromClipboard
    ReadClip = d.GetText
End Function

' clipboard จากเว็บ
'   บรรทัดเดียว : FGFIND <tab> GRADE <tab> COLOR <tab> QTY <tab> UNIT <tab> LOT <tab> DOC
'   หลายรายการ  : FGFIND_BATCH <tab> DOC <tab> จำนวนบรรทัด
'                 NO <tab> GRADE <tab> COLOR <tab> QTY <tab> UNIT <tab> LOT <tab> ส่วนที่ขาด(0/1)   (LOT ว่าง = Any Lot)
Public Sub FGFind_FromClipboard()
    Dim ls As Variant
    ls = Split(Replace(ReadClip(), vbCr, ""), vbLf)
    If UBound(ls) < 0 Then GoTo NotFound
    If UCase(Left(ls(0), 12)) = "FGFIND_BATCH" Then FGFind_Batch ls: Exit Sub
    If UCase(Left(ls(0), 7)) = "FGFIND" & vbTab Then FGFind_One Split(ls(0), vbTab): Exit Sub
NotFound:
    MsgBox "ไม่พบข้อมูลจากระบบคลัง RM/FG" & vbCrLf & _
           "กดปุ่ม ""หาใน SAP"" หรือ ""หาใน SAP ทั้งหมด"" ในหน้าเบิกจาก SAP ก่อน แล้วกด Ctrl+Shift+F", vbExclamation, "FG_Find"
End Sub

'================ บรรทัดเดียว : เปิดหน้าค้นหาแล้วหยุดให้เลือกเอง ================
Private Sub FGFind_One(t As Variant)
    Dim sGrade As String, sColor As String, sQty As String, sUnit As String, sLot As String
    If UBound(t) < 2 Then Exit Sub
    sGrade = t(1): sColor = t(2)
    If UBound(t) >= 3 Then sQty = t(3)
    If UBound(t) >= 4 Then sUnit = t(4)
    If UBound(t) >= 5 Then sLot = t(5)
    If Not SAP_READY Then
        MsgBox "ยังไม่ได้ใส่สคริปต์ SAP ในโมดูล FGFind" & vbCrLf & _
               "ข้อมูลที่ได้รับ: " & sGrade & " " & sColor & " " & sQty & " " & sUnit & _
               IIf(sLot = "", " (Any Lot)", " Lot " & sLot), vbInformation, "FG_Find"
        Exit Sub
    End If
    If Not Attach() Then Exit Sub
    On Error GoTo Failed
    SAP_OpenSearch sGrade, sColor
    AppActivate session.ActiveWindow.Text      ' หยุดตรงนี้ ให้เลือก Lot / Packing แล้ว Save เอง
    Exit Sub
Failed:
    MsgBox "SAP ทำงานไม่สำเร็จ: " & Err.Description, vbExclamation, "FG_Find"
End Sub

'================ หลายรายการ : ค้นทุกบรรทัด เลือก Lot / Packing ให้ ================
Private Sub FGFind_Batch(ls As Variant)
    Dim h As Variant, t As Variant, ws As Worksheet, i As Long, r As Long, nLine As Long
    h = Split(ls(0), vbTab)
    If SAP_READY Then
        If Not Attach() Then Exit Sub
    End If
    Set ws = OutSheet(True)
    ws.Range("O1").Value = IIf(UBound(h) >= 1, h(1), "")
    ws.Range("A1").Value = "ใบงาน " & ws.Range("O1").Value & "  -  ค้นเมื่อ " & Format(Now, "dd/mm/yyyy hh:nn") & _
        IIf(SAP_READY, "", "  -  โหมดทดลอง: ข้อมูลจากชีต " & TEST_SHEET & " ไม่ใช่ SAP")
    r = 3
    Application.ScreenUpdating = False
    For i = 1 To UBound(ls)
        t = Split(ls(i), vbTab)
        If UBound(t) >= 5 Then
            nLine = nLine + 1
            Application.StatusBar = "FG_Find: ค้นบรรทัด " & nLine & " " & t(1) & " " & t(2)
            r = DoLine(ws, r, t)
        End If
    Next
    Application.StatusBar = False
    Application.ScreenUpdating = True
    ws.Columns("A:M").AutoFit
    ws.Activate
    ws.Range("A3").Select
    MsgBox "ค้นครบ " & nLine & " บรรทัด" & vbCrLf & Summary(ws) & vbCrLf & vbCrLf & _
           "ตรวจชีต " & OUT_SHEET & " - คอลัมน์ ""เบิก"" = Y คือจะเบิก (ลบ Y ออกถ้าไม่เอา)" & vbCrLf & _
           "แล้วกด Ctrl+Shift+G เพื่อกรอกใน SAP", vbInformation, "FG_Find"
End Sub

' ค้น 1 บรรทัด แล้วเขียนผลลงชีต คืนค่าแถวถัดไป
Private Function DoLine(ws As Worksheet, ByVal r As Long, t As Variant) As Long
    Dim st() As StockRec, a() As StockRec, n As Long, m As Long, i As Long, k As Long
    Dim need As Double, got As Double, rest As Double, take As Long, sUnit As String, sLot As String, stt As String
    need = Val(Replace(t(3), ",", ".")): sUnit = UCase(Trim(t(4))): sLot = Trim(t(5))
    On Error GoTo Bad
    n = GetStock(CStr(t(1)), CStr(t(2)), st)
    On Error GoTo 0
    For i = 1 To n                                   ' Lot ตามใบงาน (ว่าง = Any Lot ใช้ได้ทุก Lot)
        If sLot = "" Or LotKey(st(i).Lot) = LotKey(sLot) Then
            m = m + 1: ReDim Preserve a(1 To m): a(m) = st(i)
        End If
    Next
    If m = 0 Then
        PutRow ws, r, t, "", 0, 0, 0, 0, IIf(n = 0, "ไม่พบใน SAP", "ไม่พบ Lot นี้ (มี Lot อื่น " & n & " รายการ)"), 3
        DoLine = r + 1: Exit Function
    End If
    SortStock a, m                                   ' Lot เก่าก่อน - ถุงใหญ่ก่อน
    If sUnit <> "KG" Then                            ' หน่วยชิ้น/ชุด : แสดงที่มี ให้เลือกเอง
        For i = 1 To m
            PutRow ws, r, t, a(i).Lot, a(i).Pack, 0, 0, a(i).Avail, "หน่วย " & sUnit & " เลือกเอง", 2: r = r + 1
        Next
        DoLine = r: Exit Function
    End If
    For i = 1 To m                                   ' ถุงเต็มก่อน ไม่เบิกเกิน
        rest = need - got
        If rest <= 0.0001 Then Exit For
        If a(i).Pack > 0 Then
            take = Int(rest / a(i).Pack + 0.0001)
            If take > Int(a(i).Avail / a(i).Pack + 0.0001) Then take = Int(a(i).Avail / a(i).Pack + 0.0001)
            a(i).Used = take * a(i).Pack
        Else
            a(i).Used = IIf(a(i).Avail < rest, a(i).Avail, rest)
        End If
        got = got + a(i).Used
    Next
    rest = need - got
    If rest > 0.0001 And ALLOW_OVER Then             ' เศษ : ถุงเล็กสุดที่พอ
        k = 0
        For i = 1 To m
            If a(i).Pack >= rest And a(i).Avail - a(i).Used >= a(i).Pack - 0.0001 Then
                If k = 0 Then
                    k = i
                ElseIf a(i).Pack < a(k).Pack Then
                    k = i
                End If
            End If
        Next
        If k > 0 Then a(k).Used = a(k).Used + a(k).Pack: got = got + a(k).Pack
    End If
    rest = need - got
    If got <= 0.0001 Then
        PutRow ws, r, t, a(1).Lot, a(1).Pack, 0, 0, a(1).Avail, "เศษไม่ครบถุง เลือก Packing เอง", 2
        DoLine = r + 1: Exit Function
    End If
    If rest > 0.0001 Then
        stt = "ไม่ครบ ขาด " & Format(rest, "#,##0.###") & " kg"
    ElseIf rest < -0.0001 Then
        stt = "พร้อมเบิก (เกิน " & Format(-rest, "#,##0.###") & " kg)"
    Else
        stt = "พร้อมเบิก"
    End If
    For i = 1 To m
        If a(i).Used > 0.0001 Then
            PutRow ws, r, t, a(i).Lot, a(i).Pack, IIf(a(i).Pack > 0, Round(a(i).Used / IIf(a(i).Pack > 0, a(i).Pack, 1), 0), 0), _
                   a(i).Used, a(i).Avail, stt, IIf(rest > 0.0001, 2, 1), True
            r = r + 1
        End If
    Next
    DoLine = r
    Exit Function
Bad:
    PutRow ws, r, t, "", 0, 0, 0, 0, "ค้นไม่สำเร็จ: " & Err.Description, 3
    DoLine = r + 1
End Function

Private Function GetStock(ByVal g As String, ByVal c As String, st() As StockRec) As Long
    If SAP_READY Then
        SAP_OpenSearch g, c
        GetStock = SAP_ReadStock(st)
    Else
        GetStock = TestStock(g, c, st)
    End If
End Function

'================ กรอกรายการเบิกใน SAP (Ctrl+Shift+G) ================
Public Sub FGFind_Confirm()
    Dim ws As Worksheet, r As Long, n As Long, txt As String
    On Error Resume Next
    Set ws = ThisWorkbook.Worksheets(OUT_SHEET)
    On Error GoTo 0
    If ws Is Nothing Then MsgBox "ยังไม่มีชีต " & OUT_SHEET & " กดปุ่ม ""หาใน SAP ทั้งหมด"" แล้ว Ctrl+Shift+F ก่อน", vbExclamation, "FG_Find": Exit Sub
    For r = 3 To ws.Cells(ws.Rows.Count, 2).End(xlUp).Row
        If IsPick(ws, r) Then
            n = n + 1
            If n <= 15 Then txt = txt & vbCrLf & ws.Cells(r, 2).Value & " " & ws.Cells(r, 3).Value & " Lot " & ws.Cells(r, 7).Value & _
                " - " & ws.Cells(r, 9).Value & " ถุง x " & ws.Cells(r, 8).Value & " = " & ws.Cells(r, 10).Value & " kg"
        End If
    Next
    If n = 0 Then MsgBox "ไม่มีบรรทัดที่คอลัมน์ ""เบิก"" = Y", vbExclamation, "FG_Find": Exit Sub
    If n > 15 Then txt = txt & vbCrLf & "... และอีก " & n - 15 & " บรรทัด"
    If Not SAP_READY Then
        MsgBox "โหมดทดลอง: ยังไม่ได้ใส่สคริปต์ SAP" & vbCrLf & "รายการที่จะกรอก " & n & " บรรทัด:" & txt, vbInformation, "FG_Find": Exit Sub
    End If
    If MsgBox("กรอกรายการเบิก " & n & " บรรทัดใน SAP?" & txt & vbCrLf & vbCrLf & "(สคริปต์จะไม่กด Save ให้)", vbYesNo + vbQuestion, "FG_Find") <> vbYes Then Exit Sub
    If Not Attach() Then Exit Sub
    On Error GoTo Failed
    SAP_StartWithdraw CStr(ws.Range("O1").Value)
    n = 0
    For r = 3 To ws.Cells(ws.Rows.Count, 2).End(xlUp).Row
        If IsPick(ws, r) Then
            n = n + 1
            SAP_AddLine n, CStr(ws.Cells(r, 2).Value), CStr(ws.Cells(r, 3).Value), CStr(ws.Cells(r, 7).Value), _
                        CDbl(ws.Cells(r, 8).Value), CLng(ws.Cells(r, 9).Value), CDbl(ws.Cells(r, 10).Value)
            ws.Cells(r, 13).Value = "กรอกแล้ว"
        End If
    Next
    AppActivate session.ActiveWindow.Text
    MsgBox "กรอกใน SAP ครบ " & n & " บรรทัด" & vbCrLf & "ตรวจใน SAP แล้วกด Save เอง", vbInformation, "FG_Find"
    Exit Sub
Failed:
    MsgBox "SAP ทำงานไม่สำเร็จที่บรรทัด " & n & ": " & Err.Description & vbCrLf & "บรรทัดก่อนหน้ากรอกไปแล้ว ตรวจใน SAP ก่อน", vbExclamation, "FG_Find"
End Sub

Private Function IsPick(ws As Worksheet, ByVal r As Long) As Boolean
    IsPick = UCase(Trim(ws.Cells(r, 13).Value)) = "Y" And Trim(ws.Cells(r, 7).Value) <> "" And Val(ws.Cells(r, 10).Value) > 0
End Function

'======================================================================================
'  ส่วนที่ต้องใส่สคริปต์ที่อัดจาก SAP (Alt+F12 > Script Recording) เฉพาะบรรทัด session.
'  ใส่ครบแล้วเปลี่ยน SAP_READY เป็น True ด้านบน
'======================================================================================

' 1) เปิดหน้าค้นหา FG แล้วค้น Grade + Color
Private Sub SAP_OpenSearch(ByVal sGrade As String, ByVal sColor As String)
    session.FindById("wnd[0]").Maximize
    ' ตัวอย่าง (ชื่อ Transaction และ ID ช่องต้องมาจากสคริปต์ที่อัดจริง):
    '   session.FindById("wnd[0]/tbar[0]/okcd").Text = "/N<TCODE>"
    '   session.FindById("wnd[0]").SendVKey 0
    '   session.FindById("wnd[0]/usr/<ช่อง Grade>").Text = sGrade
    '   session.FindById("wnd[0]/usr/<ช่อง Color>").Text = sColor
    '   session.FindById("wnd[0]/tbar[1]/btn[8]").Press
    Err.Raise vbObjectError + 1, "FG_Find", "ยังไม่ได้ใส่สคริปต์ส่วนค้นหา (SAP_OpenSearch)"
End Sub

' 2) อ่านตารางผลค้นหา : Lot - Packing - คงเหลือ kg - วันที่  คืนค่าจำนวนแถว
Private Function SAP_ReadStock(st() As StockRec) As Long
    ' ตัวอย่างสำหรับตารางแบบ ALV Grid (ID ตารางและชื่อคอลัมน์ต้องดูจากหน้าจอจริง):
    '   Dim g As Object, i As Long, n As Long
    '   Set g = session.FindById("wnd[0]/usr/cntlGRID1/shellcont/shell")
    '   For i = 0 To g.RowCount - 1
    '       n = n + 1: ReDim Preserve st(1 To n)
    '       st(n).Lot = g.GetCellValue(i, "CHARG")
    '       st(n).Pack = Val(Replace(g.GetCellValue(i, "<คอลัมน์ Packing>"), ",", ""))
    '       st(n).Avail = Val(Replace(g.GetCellValue(i, "<คอลัมน์ คงเหลือ>"), ",", ""))
    '       st(n).DateIn = ToDate(g.GetCellValue(i, "<คอลัมน์ วันที่>"))
    '   Next
    '   SAP_ReadStock = n
    Err.Raise vbObjectError + 2, "FG_Find", "ยังไม่ได้ใส่สคริปต์ส่วนอ่านตาราง (SAP_ReadStock)"
End Function

' 3) เปิดหน้าเบิก (ใส่เลขใบงาน / ข้อมูลหัวเอกสาร)
Private Sub SAP_StartWithdraw(ByVal sDoc As String)
    session.FindById("wnd[0]").Maximize
    Err.Raise vbObjectError + 3, "FG_Find", "ยังไม่ได้ใส่สคริปต์ส่วนเปิดหน้าเบิก (SAP_StartWithdraw)"
End Sub

' 4) กรอก 1 บรรทัดเบิก : เลือก Lot และ Packing ใส่จำนวนถุง/kg  (ห้ามกด Save ในนี้)
Private Sub SAP_AddLine(ByVal idx As Long, ByVal sGrade As String, ByVal sColor As String, ByVal sLot As String, _
                        ByVal pack As Double, ByVal bags As Long, ByVal kg As Double)
    Err.Raise vbObjectError + 4, "FG_Find", "ยังไม่ได้ใส่สคริปต์ส่วนกรอกบรรทัดเบิก (SAP_AddLine)"
End Sub

'================ ตัวช่วย ================
Private Function Attach() As Boolean
    W_System = Sheet3.Range("b2").Value        ' ชื่อระบบ+client จากชีต Config เหมือนงานอื่น
    g_err = False
    Attach = Attach_Session
End Function

Private Function OutSheet(ByVal clear As Boolean) As Worksheet
    Dim ws As Worksheet
    On Error Resume Next
    Set ws = ThisWorkbook.Worksheets(OUT_SHEET)
    On Error GoTo 0
    If ws Is Nothing Then
        Set ws = ThisWorkbook.Worksheets.Add(After:=ThisWorkbook.Worksheets(ThisWorkbook.Worksheets.Count))
        ws.Name = OUT_SHEET
    End If
    If clear Then
        ws.Cells.Clear
        ws.Range("A2:M2").Value = Array("#", "Grade", "Color", "ต้องการ", "หน่วย", "Lot ใบงาน", "Lot ที่เลือก", "Packing (kg/ถุง)", "จำนวนถุง", "kg ที่เบิก", "คงเหลือใน SAP", "สถานะ", "เบิก")
        ws.Range("A2:M2").Font.Bold = True
        ws.Range("A2:M2").Interior.Color = RGB(226, 232, 240)
        ws.Range("A1").Font.Bold = True
        ws.Range("O1").Font.Color = RGB(255, 255, 255)
    End If
    Set OutSheet = ws
End Function

' lvl: 1 = พร้อม (เขียว) 2 = ตรวจ (เหลือง) 3 = ไม่พบ (แดง)
Private Sub PutRow(ws As Worksheet, ByVal r As Long, t As Variant, ByVal sLot As String, ByVal pack As Double, ByVal bags As Long, _
                   ByVal kg As Double, ByVal avail As Double, ByVal stt As String, ByVal lvl As Long, Optional ByVal pick As Boolean = False)
    ws.Cells(r, 1).Value = t(0)
    ws.Cells(r, 2).Value = t(1)
    ws.Cells(r, 3).Value = t(2)
    ws.Cells(r, 4).Value = Val(Replace(t(3), ",", "."))
    ws.Cells(r, 5).Value = t(4)
    ws.Cells(r, 6).Value = IIf(Trim(t(5)) = "", "Any Lot", t(5)) & IIf(UBound(t) >= 6, IIf(Trim(t(6)) = "1", " (ส่วนที่ขาด)", ""), "")
    ws.Cells(r, 7).NumberFormat = "@": ws.Cells(r, 7).Value = sLot
    If pack > 0 Then ws.Cells(r, 8).Value = pack
    If bags > 0 Then ws.Cells(r, 9).Value = bags
    If kg > 0 Then ws.Cells(r, 10).Value = kg
    If avail > 0 Then ws.Cells(r, 11).Value = avail
    ws.Cells(r, 12).Value = stt
    ws.Cells(r, 12).Interior.Color = Choose(lvl, RGB(220, 252, 231), RGB(254, 243, 199), RGB(254, 226, 226))
    If pick Then ws.Cells(r, 13).Value = "Y"
    ws.Range(ws.Cells(r, 4), ws.Cells(r, 4)).NumberFormat = "#,##0.###"
    ws.Range(ws.Cells(r, 8), ws.Cells(r, 11)).NumberFormat = "#,##0.###"
End Sub

Private Function Summary(ws As Worksheet) As String
    Dim r As Long, ok As Long, chk As Long, bad As Long, s As String
    For r = 3 To ws.Cells(ws.Rows.Count, 2).End(xlUp).Row
        s = ws.Cells(r, 12).Value
        If InStr(s, "พร้อมเบิก") = 1 Then
            ok = ok + 1
        ElseIf InStr(s, "ไม่พบ") = 1 Or InStr(s, "ค้นไม่") = 1 Then
            bad = bad + 1
        Else
            chk = chk + 1
        End If
    Next
    Summary = "พร้อมเบิก " & ok & " - ต้องตรวจ " & chk & " - ไม่พบ " & bad
End Function

Private Function LotKey(ByVal s As String) As String
    Dim ch As Variant
    s = UCase(Trim(s))
    For Each ch In Array(" ", "-", "_", ".", "/")
        s = Replace(s, ch, "")
    Next
    LotKey = s
End Function

Private Function ToDate(ByVal v As Variant) As Date
    On Error Resume Next
    ToDate = DateSerial(2999, 1, 1)               ' ไม่มีวันที่ = เรียงไว้ท้าย
    If IsDate(v) Then ToDate = CDate(v)
End Function

' เรียง: วันที่เก่าก่อน > Lot > ถุงใหญ่ก่อน
Private Sub SortStock(a() As StockRec, ByVal m As Long)
    Dim i As Long, j As Long, x As StockRec
    For i = 2 To m
        x = a(i): j = i - 1
        Do While j >= 1
            If Not Before(x, a(j)) Then Exit Do
            a(j + 1) = a(j): j = j - 1
        Loop
        a(j + 1) = x
    Next
End Sub

Private Function Before(p As StockRec, q As StockRec) As Boolean
    If p.DateIn <> q.DateIn Then Before = p.DateIn < q.DateIn: Exit Function
    If p.Lot <> q.Lot Then Before = p.Lot < q.Lot: Exit Function
    Before = p.Pack > q.Pack
End Function

' โหมดทดลอง: อ่านสต็อกจากชีต FG_Test  (Grade | Color | Lot | Packing kg/ถุง | คงเหลือ kg | วันที่)
Private Function TestStock(ByVal g As String, ByVal c As String, st() As StockRec) As Long
    Dim ws As Worksheet, r As Long, n As Long
    On Error Resume Next
    Set ws = ThisWorkbook.Worksheets(TEST_SHEET)
    On Error GoTo 0
    If ws Is Nothing Then
        Set ws = ThisWorkbook.Worksheets.Add(After:=ThisWorkbook.Worksheets(ThisWorkbook.Worksheets.Count))
        ws.Name = TEST_SHEET
        ws.Range("A1:F1").Value = Array("Grade", "Color", "Lot", "Packing (kg/ถุง)", "คงเหลือ kg", "วันที่")
        ws.Range("A1:F1").Font.Bold = True
        ws.Range("A2:F2").Value = Array("LA611T-PCR-P12", "202B", "6X117E91", 25, 100, DateSerial(2026, 11, 2))
        ws.Range("A3:F3").Value = Array("LA611T-PCR-P12", "202B", "6X124E91", 25, 50, DateSerial(2026, 11, 20))
        ws.Range("A4:F4").Value = Array("LA611T-PCR-P12", "202B", "6X124E91", 5, 20, DateSerial(2026, 11, 20))
        ws.Columns("C").NumberFormat = "@"
    End If
    For r = 2 To ws.Cells(ws.Rows.Count, 1).End(xlUp).Row
        If LotKey(ws.Cells(r, 1).Value) = LotKey(g) And LotKey(ws.Cells(r, 2).Value) = LotKey(c) Then
            n = n + 1: ReDim Preserve st(1 To n)
            st(n).Lot = CStr(ws.Cells(r, 3).Value)
            st(n).Pack = Val(ws.Cells(r, 4).Value)
            st(n).Avail = Val(ws.Cells(r, 5).Value)
            st(n).DateIn = ToDate(ws.Cells(r, 6).Value)
        End If
    Next
    TestStock = n
End Function
