# Read-only readiness probes shared with the Windows monitor.
param([int]$Attempts=3,[int]$TimeoutSeconds=8)
Add-Type -AssemblyName System.Net.Http
$script:baseUrl='https://fwdoirnmyazhfkxdafim.supabase.co'

function Get-SenebErrorKind($Exception) {
 $fallback='Internal'
 for($e=$Exception;$null -ne $e;$e=$e.InnerException){
  if($e -is [Net.Http.HttpRequestException] -or $e -is [Net.WebException]){$fallback='Connection'}
  if($e -is [TimeoutException] -or $e -is [OperationCanceledException]){return 'Timeout'}
  if($e -is [Security.Authentication.AuthenticationException]){return 'TLS'}
  if($e -is [Net.WebException]){
   switch($e.Status.ToString()){
    NameResolutionFailure {return 'DNS'}
    ProxyNameResolutionFailure {return 'DNS'}
    TrustFailure {return 'TLS'}
    SecureChannelFailure {return 'TLS'}
    Timeout {return 'Timeout'}
   }
  }
  if($e -is [Net.Sockets.SocketException]){
   switch($e.SocketErrorCode.ToString()){
    {$_ -in 'HostNotFound','NoData','TryAgain','NoRecovery'} {return 'DNS'}
    TimedOut {return 'Timeout'}
    default {return 'Connection'}
   }
  }
 }
 return $fallback
}
function Invoke-SenebHttp([string]$Probe,[string]$PublicKey) {
 $url=switch($Probe){
  Internet {'https://www.gstatic.com/generate_204'}
  Gateway {"$script:baseUrl/rest/v1/"}
  Auth {"$script:baseUrl/auth/v1/health"}
  Providers {"$script:baseUrl/auth/v1/settings"}
  default {throw 'Unknown probe'}
 }
 $handler=New-Object Net.Http.HttpClientHandler
 $handler.AllowAutoRedirect=$false
 $handler.UseCookies=$false
 $client=New-Object Net.Http.HttpClient($handler)
 $response=$null
 try{
  $client.Timeout=[TimeSpan]::FromSeconds($TimeoutSeconds)
  $client.MaxResponseContentBufferSize=65536
  if($Probe -in 'Auth','Providers'){$client.DefaultRequestHeaders.Add('apikey',$PublicKey)}
  $response=$client.GetAsync($url).GetAwaiter().GetResult()
  $retry=0
  $header=$response.Headers.RetryAfter
  if($header.Delta){$retry=$header.Delta.TotalSeconds}
  elseif($header.Date){$retry=($header.Date-[DateTimeOffset]::UtcNow).TotalSeconds}
  [pscustomobject]@{Code=[int]$response.StatusCode;Body=$response.Content.ReadAsStringAsync().GetAwaiter().GetResult();Retry=[Math]::Max(0.0,[double]$retry)}
 }finally{if($response){$response.Dispose()};$client.Dispose()}
}
function Get-SenebHttpKind($Probe,$Reply) {
 $code=$Reply.Code
 if($Probe -eq 'Internet' -and $code -eq 204){return 'OK'}
 if($code -eq 401 -and $Probe -eq 'Gateway'){
  try{if(($Reply.Body|ConvertFrom-Json).message -ceq 'No API key found in request'){return 'OK'}}catch{}
 }
 if($code -eq 429){return 'RateLimited'}
 if($code -eq 408 -or $code -eq 504){return 'HttpTimeout'}
 if($code -in 401,403){return 'AccessDenied'}
 if($code -ge 500){return 'HttpServer'}
 if($code -ge 400){return 'HttpClient'}
 if($code -ge 300){return 'Redirect'}
 if($code -ne 200 -or $Probe -notin 'Auth','Providers'){return 'UnexpectedResponse'}
 try{$json=$Reply.Body|ConvertFrom-Json -ErrorAction Stop}catch{return 'InvalidResponse'}
 if($Probe -eq 'Auth'){
  if($json.name -is [string] -and $json.name -match 'GoTrue' -and $json.version -is [string] -and $json.version){return 'OK'}
  return 'InvalidResponse'
 }
 if($json.external.google -isnot [bool] -or $json.external.email -isnot [bool]){return 'InvalidResponse'}
 if(!$json.external.google -and !$json.external.email){return 'BothDisabled'}
 if(!$json.external.google){return 'GoogleDisabled'}
 if(!$json.external.email){return 'EmailDisabled'}
 return 'OK'
}
function Get-SenebDelayMs([int]$Number,[double]$RetryAfter){
 $delay=500*[Math]::Pow(2,$Number-1)+(Get-Random -Minimum 0 -Maximum 251)
 [Math]::Max([double]$delay,[Math]::Ceiling($RetryAfter*1000))
}
function Test-SenebProbe([string]$Probe,[string]$PublicKey){
 $watch=[Diagnostics.Stopwatch]::StartNew()
 $history=@()
 for($i=1;$i -le $Attempts;$i++){
  $code=0;$retry=0;$start=$watch.ElapsedMilliseconds
  try{

   $reply=Invoke-SenebHttp $Probe $PublicKey
   $code=$reply.Code;$retry=$reply.Retry
   $kind=Get-SenebHttpKind $Probe $reply
  }catch{$kind=Get-SenebErrorKind $_.Exception}
  $history+=@{ms=$watch.ElapsedMilliseconds-$start;http=$code;result=$kind}
  if($kind -notin 'DNS','Timeout','Connection','HttpTimeout','RateLimited','HttpServer' -or $i -eq $Attempts -or $retry -gt 5){break}
  $wait=Get-SenebDelayMs $i $retry
  Start-Sleep -Milliseconds ([int]$wait)
 }
 [pscustomobject]@{result=$kind;http=$code;ms=$watch.ElapsedMilliseconds;attempts=$history}
}
function Read-SenebHealth([string]$PublicKey){
 $sw=[Diagnostics.Stopwatch]::StartNew()
 $checks=[ordered]@{}
 $limited=$false
 foreach($p in 'Internet','Gateway','Auth','Providers'){
  if($limited){$checks[$p]=@{result='SkippedAfter429'};continue}
  if($p -in 'Auth','Providers' -and $PublicKey -cnotmatch '^sb_publishable_[A-Za-z0-9_-]{12,200}$'){
   $checks[$p]=@{result='ConfigError'};continue
  }
  $checks[$p]=Test-SenebProbe $p $PublicKey
  if($p -ne 'Internet' -and $checks[$p].result -eq 'RateLimited'){$limited=$true}
 }
 $google='Unknown';$email='Unknown'
 $setting=$checks.Providers.result
 if($setting -in 'OK','GoogleDisabled','EmailDisabled','BothDisabled'){
  $google=if($setting -in 'GoogleDisabled','BothDisabled'){'Disabled'}else{'Enabled'}
  $email=if($setting -in 'EmailDisabled','BothDisabled'){'Disabled'}else{'Enabled'}
 }
 $net=$checks.Internet.result;$gate=$checks.Gateway.result
 $auth=$checks.Auth.result;$providers=$checks.Providers.result
 $unreachable=@('DNS','Connection','Timeout')
 $state='Ready';$level='Success'
 if($net -in $unreachable -and $gate -in $unreachable -and $auth -in $unreachable -and $providers -in $unreachable){
   $state='NetworkUnreachable';$level='Warning'
 }elseif($limited){$state='ProjectRateLimited';$level='Warning'}
 elseif($auth -eq 'ConfigError'){$state='MonitorConfig';$level='Failure'}
 elseif($gate -ne 'OK' -and $auth -ne 'OK' -and $providers -ne 'OK'){
   $state='ProjectUnreachable';$level='Failure'
 }elseif($auth -ne 'OK'){$state='AuthCheckFailed';$level='Failure'}
 elseif($providers -like '*Disabled'){$state=$providers;$level=if($providers -eq 'BothDisabled'){'Failure'}else{'Warning'}}
 elseif($providers -ne 'OK'){$state='SettingsUnverified';$level='Warning'}
 elseif($gate -ne 'OK'){$state='GatewayUnverified';$level='Warning'}
 elseif($net -ne 'OK'){$state='InternetProbeFailed';$level='Warning'}
 [pscustomobject][ordered]@{utc=[DateTimeOffset]::UtcNow.ToString('o');state=$state;level=$level;login='NotTested';providers=@{google=$google;email=$email};ms=$sw.ElapsedMilliseconds;checks=$checks}
}
