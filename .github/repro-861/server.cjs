const http=require('node:http'),fs=require('node:fs'),path=require('node:path')
const web=path.resolve(process.argv[2])
let observation = {}
const scenario=process.env.SCENARIO||'manual'
const picker=scenario.startsWith('picker-')
const quick=scenario==='quick'||scenario==='picker-quick'
const demoCode={Code:'000861',Secret:'fixture-only'}
const host='127.0.0.1',port=18612
const uid='1234567890abcdef1234567890abcdef', serverId='f'.repeat(32)
const info={LocalAddress:'http://127.0.0.1:18612',ServerName:'Jellyfin 861 Test',Version:'12.4.0',ProductName:'Jellyfin Server',Id:serverId,StartupWizardCompleted:true,OperatingSystem:'Linux'}
const user={Name:'demo',ServerId:serverId,Id:uid,HasPassword:true,HasConfiguredPassword:true,EnableAutoLogin:false,Configuration:{AudioLanguagePreference:'eng',SubtitleMode:'Default',PlayDefaultAudioTrack:true,EnableLocalPassword:false,OrderedViews:[],MyMediaExcludes:[],LatestItemsExcludes:[],GroupedFolders:[],EnableNextEpisodeAutoPlay:true,DisplayCollectionsView:false},Policy:{IsAdministrator:false,IsDisabled:false,EnableMediaPlayback:true,EnableAllFolders:true,EnableAllChannels:true,EnableAllDevices:true,EnableContentDownloading:true,BlockedTags:[],BlockedMediaFolders:[],BlockedChannels:[],EnabledFolders:[],EnabledChannels:[],EnabledDevices:[],AccessSchedules:[]}}
const empty={Items:[],TotalRecordCount:0,StartIndex:0}
const mimes={'.html':'text/html','.js':'application/javascript','.css':'text/css','.json':'application/json','.svg':'image/svg+xml','.jpg':'image/jpeg','.png':'image/png','.woff':'font/woff','.woff2':'font/woff2','.ttf':'font/ttf','.wasm':'application/wasm','.webmanifest':'application/manifest+json'}
const server=http.createServer((req,res)=>{
 if(req.headers.host!==host+':'+port && req.headers.host!=='localhost:'+port){res.writeHead(400);return res.end()}
 const uri=new URL(req.url,info.LocalAddress).pathname
 const send=(status,mime,body)=>{res.writeHead(status,{'Content-Type':mime,'Cache-Control':'no-store'}); res.end(body)}
 const json=obj=>send(200,'application/json',JSON.stringify(obj))
 if(uri==='/__861'){
  if(req.method==='GET')return json(observation)
  let body=''
  req.setEncoding('utf8')
  req.on('data', chunk=>{if(body.length<1000)body+=chunk})
  req.on('end',()=>{
   try {observation={...JSON.parse(body),ts:Date.now()}}catch{}
   send(204,'text/plain','')
  })
  return
 }
 req.resume()
 if(uri==='/__861.js')return send(200,mimes['.js'],fs.readFileSync(path.join(__dirname,'observe.js')))
 if(uri==='/web/index.html')return send(200,mimes['.html'],fs.readFileSync(path.join(web,'index.html'),'utf8').replace('</body>','<script src="/__861.js"></script></body>'))
 if(uri==='/'||uri==='/web'){res.writeHead(302,{Location:'/web/index.html'});return res.end()}
 if(uri.startsWith('/web/')){
  const f=path.join(web,uri.slice(5).replace(/%40/g, '@')||'index.html')
  if(f.startsWith(web+'/')&&fs.existsSync(f)&&fs.statSync(f).isFile())return send(200,mimes[path.extname(f)]||'application/octet-stream',fs.readFileSync(f))
  return send(404,'text/plain','')
 }
 const p=uri.toLowerCase().replace(/^\/(emby|jellyfin)\//,'/').replace(/\/$/,'')
 if(p==="/users/authenticatebyname")console.log("Simulated sign-in")
 if(p==='/system/info/public'||p==='/system/info')return json(info)
 if(p==='/system/ping')return send(200,'text/plain','Jellyfin Server')
 if(p==='/quickconnect/enabled')return json(quick)
 if(quick&&p==='/quickconnect/initiate')return json({...demoCode,Authenticated:false})
 if(quick&&p==='/quickconnect/connect')return json({...demoCode,Authenticated:true})
 if(quick&&p==='/users/authenticatewithquickconnect')console.log("Simulated Quick Connect")
 if(p==='/branding/configuration')return json({LoginDisclaimer:'Local simulated API',CustomCss:'',SplashscreenEnabled:false})
 if(p.startsWith('/branding/css'))return send(200,'text/css','')
 if(p.startsWith('/branding/'))return send(404,'text/plain','')
 if(p==='/users/public')return json(picker?[user]:[])
 if(p==='/users/authenticatebyname'||(quick&&p==='/users/authenticatewithquickconnect'))return json({User:user,SessionInfo:{Id:'861',UserId:uid,ServerId:serverId,UserName:user.Name,SupportedCommands:[],PlayableMediaTypes:['Audio','Video']},AccessToken:'local-demo-only-861',ServerId:serverId})
 if(p==='/users/me'||p==='/users/'+uid)return json(user)
 if(p==='/users')return json([user])
 if(p.startsWith('/displaypreferences'))return json({Id:'usersettings',SortBy:'SortName',SortOrder:'Ascending',CustomPrefs:{},Client:'emby'})
 if(p.startsWith('/items/')&&p.endsWith('/latest')||p==='/items/latest'||p.endsWith('/latest'))return json([])
 if(p==='/items/counts'||p.startsWith('/system/configuration')||p==='/plugins/configurations')return json({})
 if(p.includes('/items')||p.endsWith('/views')||p==='/userviews'||p.startsWith('/shows/')||p==='/genres'||p.startsWith('/persons'))return json(empty)
 if(p.startsWith('/search/'))return json({SearchHints:[],TotalRecordCount:0})
 if(p==='/socket')return send(404,'text/plain','')
 if(req.method==='POST')return send(204,'text/plain','')
 return json([])
})
server.listen(port,host,()=>console.log('Serving '+info.LocalAddress))
