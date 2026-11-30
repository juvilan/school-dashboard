# 학교 대시보드: sdash-dl: 주소를 받아 처리한다 (이 PC 설정이 %LOCALAPPDATA%\SchoolDashboard 에 둠)
#  sdash-dl:open            → 탐색기로 다운로드 폴더
#  sdash-dl:folder?p=<경로> → 선생님이 적어 둔 자주 가는 PC 폴더를 탐색기로 (폴더만, 파일·프로그램은 열지 않음)
#  sdash-dl:pick?n=<번호>   → 폴더 고르는 창 → 결과를 클립보드로
#  sdash-dl:apps?n=<번호>   → 앱 고르는 창 → 고른 앱을 이 PC 에 적어 두고(apps.json), 번호·이름·아이콘을 클립보드로
#  sdash-dl:app?i=<앱 번호> → 선생님이 고르는 창에서 직접 고른 앱만 연다
#  그 밖의 주소(예전 판의 latest 등)도 다운로드 폴더만 연다.
param([string]$u = '')
# open.vbs 는 명령 줄에서 %이름% 이 환경 변수로 바뀌지 않게 % 를 { 로 바꿔 넘긴다 (주소에는 { 가 없음: 대시보드는 %7B 로 씀)
$u = $u.Replace('{', '%')

# 자주 가는 폴더: 드라이브 글자로 시작하는, 지금 있는 "폴더"만 연다.
# \\서버\ 같은 네트워크 주소는 열지 않는다 (다른 사이트가 이 주소로 PC 의 로그인 정보를 남의 서버에 보내게 하는 것을 막음).
# 파일·프로그램·압축 파일은 폴더가 아니라서 열리지 않는다.
# 학교 공유 폴더를 연결한 Z: 같은 네트워크 드라이브는 일부러 허용한다 (선생님이 쓰는 주된 폴더일 수 있음).
# 그 드라이브가 가리키는 서버는 선생님이 직접 연결한 곳이라, 바깥 사이트가 서버를 고를 수는 없다. (C 리뷰 2026-11-06 검토)
if ($u -match '^sdash-dl:/*folder\?p=([^&]*)$') {
  # 경로 글자는 그대로 쓴다 (한글 정규화를 하면 다른 폴더 이름이 될 수 있음)
  $p = ''
  try { $p = [Uri]::UnescapeDataString($Matches[1]) } catch { }
  $good = $p.Length -le 240 -and $p -match '^[A-Za-z]:\\' -and $p -notmatch '[\x00-\x1f\x7f"<>|?*]' -and -not $p.Substring(2).Contains(':')
  try {
    if ($good -and (Test-Path -LiteralPath $p -PathType Container -ErrorAction Stop)) {
      Invoke-Item -LiteralPath (Get-Item -LiteralPath $p -Force -ErrorAction Stop).FullName -ErrorAction Stop
      exit 0
    }
  } catch { }
  $show = if ($good) { $p } else { '(쓸 수 없는 경로)' }
  try { [void](New-Object -ComObject WScript.Shell).Popup("폴더를 찾지 못했어요.`n$show`n`n대시보드 맨 위 ✎ 에서 경로를 확인해 주세요.", 0, '학교 대시보드', 48) } catch { }
  exit 0
}

# 폴더 찾기: 윈도우 폴더 고르는 창(트리)을 띄우고, 결과를 클립보드에 "SDASH-PICK|요청번호|경로" 로 넣는다
# (취소는 경로 없이). 대시보드가 자기 요청번호인지 보고 칸에 넣는다. 고르기만 하고 아무것도 열거나 바꾸지 않는다.
# 다른 사이트도 이 주소를 부를 수는 있지만, 선생님이 폴더를 고르고 그 사이트에 클립보드 읽기까지 허락해야
# 경로(파일 내용 아님)를 볼 수 있다. 창 문구에 클립보드로 간다는 것을 적어 둔다. (C 리뷰 2026-11-06)
if ($u -match '^sdash-dl:/*pick\?n=([0-9a-f]{8,32})$') {
  $n = $Matches[1]
  try {
    Add-Type -AssemblyName System.Windows.Forms
    [System.Windows.Forms.Application]::EnableVisualStyles()
    # 숨은 창에서 띄우면 크롬 뒤로 숨을 수 있어서, 맨 위에 뜨는 보이지 않는 창을 주인으로 둔다
    $owner = New-Object System.Windows.Forms.Form -Property @{ TopMost = $true; ShowInTaskbar = $false; Width = 1; Height = 1; StartPosition = 'CenterScreen'; Opacity = 0 }
    $owner.Show(); $owner.Activate()
    $d = New-Object System.Windows.Forms.FolderBrowserDialog
    $d.Description = '학교 대시보드에 넣을 폴더를 골라 [확인]을 눌러 주세요. 고른 경로는 클립보드로 복사돼요.'
    $d.ShowNewFolderButton = $false
    $d.RootFolder = 'MyComputer'
    $p = ''
    if ($d.ShowDialog($owner) -eq 'OK' -and $d.SelectedPath) { $p = $d.SelectedPath }
    [System.Windows.Forms.Clipboard]::SetText("SDASH-PICK|$n|$p")
    $owner.Close()
  } catch { }
  exit 0
}

# ---- 앱 바로가기 ----
# 주소에는 프로그램 경로·인자를 싣지 않는다. 선생님이 아래 고르는 창에서 고른 앱만 apps.json 에 적히고,
# 주소의 무작위 번호(128비트)가 거기 있을 때만 연다. 다른 사이트는 번호를 몰라서 프로그램을 고르거나 열 수 없다.
$AppsFile = Join-Path $PSScriptRoot 'apps.json'
function Read-Apps {
  if (-not (Test-Path -LiteralPath $AppsFile)) { return }
  $j = [IO.File]::ReadAllText($AppsFile) | ConvertFrom-Json
  foreach ($a in $j.apps) { if ($a.id -and $a.target) { $a } }
}
function Test-AppFile([string]$p) {
  return ($p -match '^[A-Za-z]:\\' -and $p -match '\.(exe|lnk)$' -and -not $p.Substring(2).Contains(':'))
}
function Show-Note([string]$m) {
  try { [void](New-Object -ComObject WScript.Shell).Popup($m, 0, '학교 대시보드', 48) } catch { }
}

if ($u -match '^sdash-dl:/*app\?i=([0-9a-f]{32})$') {
  $id = $Matches[1]
  $app = $null
  try { $app = Read-Apps | Where-Object { $_.id -eq $id } | Select-Object -First 1 } catch { }
  if (-not $app) {
    Show-Note "이 PC 에서 고른 앱이 아니에요.`n`n앱 바로가기는 PC 마다 따로라서, 대시보드에서 [+ 앱 추가]로 다시 골라 주세요."
    exit 0
  }
  try {
    if ($app.kind -eq 'app') {
      # 시작 메뉴 앱: 지워진 앱이면 탐색기가 엉뚱한 폴더를 열어서 먼저 있는지 본다
      $item = (New-Object -ComObject Shell.Application).NameSpace('shell:AppsFolder').ParseName($app.target)
      if (-not $item) { throw '없음' }
      Start-Process -FilePath (Join-Path $env:SystemRoot 'explorer.exe') -ArgumentList ('"shell:AppsFolder\' + $app.target + '"') -ErrorAction Stop
    } else {
      if (-not (Test-AppFile $app.target) -or -not (Test-Path -LiteralPath $app.target -PathType Leaf)) { throw '없음' }
      $si = New-Object Diagnostics.ProcessStartInfo
      $si.FileName = $app.target
      $si.UseShellExecute = $true
      $si.WorkingDirectory = [IO.Path]::GetDirectoryName($app.target)
      [void][Diagnostics.Process]::Start($si)
    }
  } catch {
    $x = $_.Exception
    while ($x.InnerException) { $x = $x.InnerException }
    if ($x -is [ComponentModel.Win32Exception] -and $x.NativeErrorCode -eq 1223) { exit 0 } # 관리자 허용 창에서 [아니요]
    Show-Note "앱을 열지 못했어요: $($app.name)`n`n앱을 지웠거나 옮겼다면 대시보드에서 다시 골라 주세요."
  }
  exit 0
}

# 앱 아이콘(48px PNG)을 base64 로. 못 얻으면 '' (대시보드는 첫 글자를 보여 줌)
function Get-AppIcon([string]$parse) {
  try {
    Add-Type -ReferencedAssemblies System.Drawing -ErrorAction Stop -TypeDefinition @'
using System;
using System.Drawing;
using System.Drawing.Imaging;
using System.IO;
using System.Runtime.InteropServices;
[StructLayout(LayoutKind.Sequential)] public struct SdashSize { public int cx; public int cy; }
[StructLayout(LayoutKind.Sequential)] public struct SdashBmi {
  public int biSize, biWidth, biHeight; public short biPlanes, biBitCount;
  public int biCompression, biSizeImage, biX, biY, biUsed, biImportant, p1, p2, p3, p4;
}
[ComImport, Guid("bcc18b79-ba16-442f-80c4-8a59c30c463b"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
public interface ISdashImageFactory { [PreserveSig] int GetImage(SdashSize size, int flags, out IntPtr hbm); }
public static class SdashIcon {
  [DllImport("shell32.dll", CharSet = CharSet.Unicode, PreserveSig = false)]
  static extern void SHCreateItemFromParsingName(string path, IntPtr bc, ref Guid iid, [MarshalAs(UnmanagedType.Interface)] out ISdashImageFactory item);
  [DllImport("gdi32.dll")] static extern bool DeleteObject(IntPtr h);
  [DllImport("gdi32.dll")] static extern int GetDIBits(IntPtr dc, IntPtr bmp, uint start, uint lines, byte[] bits, ref SdashBmi bi, uint usage);
  [DllImport("user32.dll")] static extern IntPtr GetDC(IntPtr w);
  [DllImport("user32.dll")] static extern int ReleaseDC(IntPtr w, IntPtr dc);
  public static string Png(string path, int px) {
    Guid iid = new Guid("bcc18b79-ba16-442f-80c4-8a59c30c463b");
    ISdashImageFactory f;
    SHCreateItemFromParsingName(path, IntPtr.Zero, ref iid, out f);
    SdashSize s = new SdashSize(); s.cx = px; s.cy = px;
    IntPtr hbm;
    if (f.GetImage(s, 4, out hbm) != 0) return "";
    IntPtr dc = GetDC(IntPtr.Zero);
    try {
      SdashBmi bi = new SdashBmi(); bi.biSize = 40;
      if (GetDIBits(dc, hbm, 0, 0, null, ref bi, 0) == 0) return "";
      int w = bi.biWidth, h = Math.Abs(bi.biHeight);
      if (w < 1 || h < 1 || w > 256 || h > 256) return "";
      bi.biHeight = -h; bi.biPlanes = 1; bi.biBitCount = 32; bi.biCompression = 0; bi.biSizeImage = 0; bi.biUsed = 0; bi.biImportant = 0;
      byte[] px32 = new byte[w * h * 4];
      if (GetDIBits(dc, hbm, 0, (uint)h, px32, ref bi, 0) == 0) return "";
      bool alpha = false;
      for (int i = 3; i < px32.Length; i += 4) if (px32[i] != 0) { alpha = true; break; }
      using (Bitmap b = new Bitmap(w, h, alpha ? PixelFormat.Format32bppPArgb : PixelFormat.Format32bppRgb)) {
        BitmapData d = b.LockBits(new Rectangle(0, 0, w, h), ImageLockMode.WriteOnly, b.PixelFormat);
        for (int y = 0; y < h; y++) Marshal.Copy(px32, y * w * 4, new IntPtr(d.Scan0.ToInt64() + (long)y * d.Stride), w * 4);
        b.UnlockBits(d);
        using (MemoryStream m = new MemoryStream()) { b.Save(m, ImageFormat.Png); return Convert.ToBase64String(m.ToArray()); }
      }
    } finally { ReleaseDC(IntPtr.Zero, dc); DeleteObject(hbm); }
  }
}
'@
    $b64 = [SdashIcon]::Png($parse, 48)
    if ($b64.Length -le 19000) { return $b64 }
  } catch { }
  return ''
}

# 앱 고르기: 시작 메뉴의 앱 목록(검색)이나 파일에서 고른다. 결과는 클립보드 "SDASH-APP|요청번호|앱번호|이름|아이콘".
# 취소는 "SDASH-APP|요청번호|||". 고르기만 하고 앱을 열지는 않는다. (다른 사이트가 이 창을 띄울 수는 있어도,
# 선생님이 앱을 고르고 그 사이트에 클립보드 읽기까지 허락해야 번호를 알 수 있다)
if ($u -match '^sdash-dl:/*apps\?n=([0-9a-f]{8,32})$') {
  $n = $Matches[1]
  try {
    Add-Type -AssemblyName System.Windows.Forms, System.Drawing
    [System.Windows.Forms.Application]::EnableVisualStyles()
    $form = New-Object System.Windows.Forms.Form -Property @{
      Text = '학교 대시보드 - 앱 고르기'; TopMost = $true; StartPosition = 'CenterScreen'; FormBorderStyle = 'FixedDialog'
      MaximizeBox = $false; MinimizeBox = $false; ClientSize = (New-Object System.Drawing.Size(420, 500))
      Font = (New-Object System.Drawing.Font('Malgun Gothic', 10))
    }
    $label = New-Object System.Windows.Forms.Label -Property @{ Text = '학교 대시보드에 넣을 앱을 골라 주세요. 목록에 없으면 [파일에서 찾기]를 눌러요.'; Left = 12; Top = 10; Width = 396; Height = 42 }
    $search = New-Object System.Windows.Forms.TextBox -Property @{ Left = 12; Top = 56; Width = 396 }
    $list = New-Object System.Windows.Forms.ListBox -Property @{ Left = 12; Top = 90; Width = 396; Height = 350; IntegralHeight = $false }
    $file = New-Object System.Windows.Forms.Button -Property @{ Text = '파일에서 찾기'; Left = 12; Top = 452; Width = 130; Height = 36 }
    $ok = New-Object System.Windows.Forms.Button -Property @{ Text = '고르기'; Left = 222; Top = 452; Width = 90; Height = 36 }
    $no = New-Object System.Windows.Forms.Button -Property @{ Text = '취소'; Left = 318; Top = 452; Width = 90; Height = 36; DialogResult = 'Cancel' }
    $form.Controls.AddRange(@($label, $search, $list, $file, $ok, $no))
    $form.AcceptButton = $ok
    $form.CancelButton = $no
    $script:all = @()
    $script:shown = @()
    $script:pick = $null
    $script:fill = {
      $q = $search.Text.Trim()
      $script:shown = @($script:all | Where-Object { -not $q -or $_.Name.IndexOf($q, [StringComparison]::CurrentCultureIgnoreCase) -ge 0 })
      $list.BeginUpdate()
      $list.Items.Clear()
      foreach ($a in $script:shown) { [void]$list.Items.Add([string]$a.Name) }
      if ($list.Items.Count) { $list.SelectedIndex = 0 }
      $list.EndUpdate()
    }
    $take = {
      if ($list.SelectedIndex -lt 0) { return }
      $a = $script:shown[$list.SelectedIndex]
      $script:pick = @{ kind = 'app'; target = [string]$a.AppID; name = [string]$a.Name }
      $form.DialogResult = 'OK'
    }
    $search.Add_TextChanged({ & $script:fill })
    $ok.Add_Click($take)
    $list.Add_DoubleClick($take)
    $file.Add_Click({
      $f = New-Object System.Windows.Forms.OpenFileDialog
      $f.Title = '대시보드에 넣을 프로그램이나 바로가기'
      $f.Filter = '프로그램·바로가기 (*.exe;*.lnk)|*.exe;*.lnk'
      $f.DereferenceLinks = $false
      $f.InitialDirectory = [Environment]::GetFolderPath('Desktop')
      if ($f.ShowDialog($form) -ne 'OK') { return }
      if (-not (Test-AppFile $f.FileName)) {
        [void][System.Windows.Forms.MessageBox]::Show($form, 'C: 나 D: 같은 드라이브에 있는 프로그램(.exe)이나 바로가기(.lnk)만 넣을 수 있어요.', '학교 대시보드')
        return
      }
      $script:pick = @{ kind = 'file'; target = $f.FileName; name = [IO.Path]::GetFileNameWithoutExtension($f.FileName) }
      $form.DialogResult = 'OK'
    })
    # 창부터 띄우고 목록을 읽는다 (느린 PC)
    $form.Add_Shown({
      $form.Activate()
      [void]$search.Focus()
      $form.Refresh()
      try { $script:all = @(Get-StartApps | Where-Object { $_.Name -and $_.AppID -and $_.AppID.IndexOf([char]34) -lt 0 } | Sort-Object Name) } catch { }
      & $script:fill
    })
    $out = "SDASH-APP|$n|||"
    # 숨겨서 실행된 프로세스의 첫 창은 같이 숨을 수 있다 → 폴더 찾기처럼 보이지 않는 주인 창을 먼저 띄운다
    $owner = New-Object System.Windows.Forms.Form -Property @{ TopMost = $true; ShowInTaskbar = $false; Width = 1; Height = 1; StartPosition = 'CenterScreen'; Opacity = 0 }
    $owner.Show(); $owner.Activate()
    $form.ShowInTaskbar = $true
    $res = $form.ShowDialog($owner)
    $owner.Close()
    if ($res -eq 'OK' -and $script:pick) {
      $sel = $script:pick
      # 두 웹판에서 같이 골라도 서로 덮어쓰지 않게 한 번에 하나씩
      $mx = New-Object Threading.Mutex($false, 'Local\SchoolDashboardApps')
      try { $got = $mx.WaitOne(10000) } catch [Threading.AbandonedMutexException] { $got = $true }
      if (-not $got) { throw '다른 창에서 앱을 저장하는 중이에요. 잠시 뒤 다시 해 주세요.' }
      try {
      # 적어 둔 파일이 깨졌으면 옆으로 치우고 새로 시작한다
      try { $apps = @(Read-Apps) } catch { Move-Item -LiteralPath $AppsFile -Destination "$AppsFile.bak" -Force -ErrorAction Stop; $apps = @() }
      $had = $apps | Where-Object { $_.kind -eq $sel.kind -and $_.target -eq $sel.target } | Select-Object -First 1
      if ($had) { $id = [string]$had.id } else {
        $id = [guid]::NewGuid().ToString('N')
        $apps += [pscustomobject]@{ id = $id; kind = $sel.kind; target = $sel.target; name = $sel.name }
        $tmp = "$AppsFile.$id.tmp"
        [IO.File]::WriteAllText($tmp, (ConvertTo-Json -InputObject @{ apps = $apps } -Depth 4))
        Move-Item -LiteralPath $tmp -Destination $AppsFile -Force -ErrorAction Stop
      }
      } finally { $mx.ReleaseMutex(); $mx.Dispose() }
      $parse = if ($sel.kind -eq 'app') { 'shell:AppsFolder\' + $sel.target } else { $sel.target }
      $name = ($sel.name -replace '[|\x00-\x1f\x7f]', ' ').Trim()
      $out = "SDASH-APP|$n|$id|$name|$(Get-AppIcon $parse)"
    }
    [System.Windows.Forms.Clipboard]::SetText($out)
  } catch {
    $why = $_.Exception.Message
    try { [System.Windows.Forms.Clipboard]::SetText("SDASH-APP|$n|||") } catch { } # 대시보드가 더 기다리지 않게
    Show-Note "앱을 고르지 못했어요: $why"
  }
  exit 0
}

# 그 밖에는 다운로드 폴더
$dl = $null
try { $dl = (New-Object -ComObject Shell.Application).NameSpace('shell:Downloads').Self.Path } catch { }
if (-not $dl -or -not (Test-Path -LiteralPath $dl)) { $dl = Join-Path $env:USERPROFILE 'Downloads' }

Start-Process explorer.exe -ArgumentList "`"$dl`""
