import Foundation
import SceneKit
import UIKit

@MainActor extension MegaKitService70 {
    func museum(_ query:String) async throws {
        // These specimens are explicitly listed in Smithsonian's CC0 highlights.
        let q=query.isEmpty ? "Triceratops":query
        let allowed=["triceratops","mammuthus","apollo","discovery"]
        guard allowed.contains(where:{q.lowercased().contains($0)}) else {
            present("Coleção CC0 verificada: Triceratops, mamute, Apollo e Discovery.")
            for term in allowed {choose(term.capitalized){[weak self] in self?.open(.museum,argument:term)}}
            return
        }
        let data=try await json("https://3d-api.si.edu/api/v1.0/content/file/search",["q":q,"file_type":"usdz"])
        let rows=(data as? [String:Any])?["rows"] as? [[String:Any]] ?? []
        for row in rows.prefix(6) {
            guard let title=row["title"] as? String,let c=row["content"] as? [String:Any],c["file_type"] as? String=="usdz",let uri=c["uri"] as? String,let url=URL(string:uri),url.host=="3d-api.si.edu",url.scheme=="https" else{continue}
            choose(title){[weak self] in self?.work{[weak self] in
                guard let self else{return};self.present("Baixando modelo CC0 otimizado para iOS…")
                let file=try await MegaNetwork70.shared.asset(url,ext:"usdz",maxBytes:16_000_000)
                let node=try await MegaGeometry70.model(file)
                try Task.checkCancellation();self.scene(node);self.present(title+" · Smithsonian CC0. Use telecinese para mover.")
            }}
        }
        present(choices.isEmpty ? "Nenhum USDZ compatível encontrado para este item.":"Escolha uma peça para baixar. Smithsonian Open Access · CC0.")
    }
    func panoramas(_ query:String) async throws {
        // A small curated index avoids downloading the full multi-megabyte catalogue.
        let items=[("Praia ao entardecer","sunset_at_the_beach"),("Montanha","kiara_1_dawn"),("Pátio histórico","courtyard"),("Bosque","forest_slope")]
        for (title,id) in items {
            choose(title){[weak self] in self?.work{[weak self] in
                guard let self else{return}
                let j=try await self.json("https://api.polyhaven.com/files/"+id) as? [String:Any]
                let hdri=j?["hdri"] as? [String:Any],resolution=hdri?["1k"] as? [String:Any],hdr=resolution?["hdr"] as? [String:Any]
                guard let raw=hdr?["url"] as? String,let url=URL(string:raw),url.host=="dl.polyhaven.org" else{throw MegaError70.message("Este panorama não tem HDR compatível no catálogo.")}
                let file=try await MegaNetwork70.shared.asset(url,ext:"hdr",maxBytes:12_000_000)
                self.scene(MegaGeometry70.panorama(file),movable:false);self.present(title+" · Poly Haven CC0. Panorama fotográfico, sem geometria reconstruída.")
            }}
        }
        present("Escolha uma paisagem fotográfica. O arquivo 1K fica em cache. Fonte: Poly Haven.")
    }
    func molecule(_ query:String) async throws {
        let translations=["agua":"water","cafeina":"caffeine","glicose":"glucose","alcool":"ethanol","aspirina":"aspirin"]
        let name=translations[query] ?? query
        let u=MegaNetwork70.url("https://pubchem.ncbi.nlm.nih.gov/rest/pug/compound/name/"+name.addingPercentEncoding(withAllowedCharacters:.urlPathAllowed)!+"/record/JSON",["record_type":"3d"])
        let bytes=try await MegaNetwork70.shared.data(u)
        guard let j=try JSONSerialization.jsonObject(with:bytes) as? [String:Any],let c=(j["PC_Compounds"] as? [[String:Any]])?.first else{throw MegaError70.message("Não encontrei uma estrutura 3D para esse composto.")}
        let node=try MegaGeometry70.molecule(c);scene(node)
        present(query.capitalized+" · estrutura PubChem. Escala ampliada para visualização; não é tamanho físico real.")
    }
    func terrain() async throws {
        let p=try await coordinate();var locations:[String]=[]
        for y in 0..<9 {for x in 0..<9 {locations.append(String(format:"%.5f,%.5f",p.latitude+Double(y-4)*0.001,p.longitude+Double(x-4)*0.001))}}
        let j=try await json("https://api.opentopodata.org/v1/mapzen",["locations":locations.joined(separator:"|")],ttl:86400*7) as? [String:Any]
        guard let rows=j?["results"] as? [[String:Any]],rows.count==81 else{throw MegaError70.message("O relevo desta área não retornou uma grade completa.")}
        let values=rows.compactMap{$0["elevation"] as? Double}
        guard values.count==81 else{throw MegaError70.message("Há pontos sem altitude nesta região.")}
        scene(MegaGeometry70.terrain(values,latitude:p.latitude))
        present("Relevo aproximado de 900 metros ao redor. Open Topo Data / Mapzen, resolução de dezenas de metros; não representa construções ou o interior da casa.")
    }
    func streets() async throws {
        let p=try await coordinate(),bbox="\(p.longitude-0.01),\(p.latitude-0.01),\(p.longitude+0.01),\(p.latitude+0.01)"
        let j=try await json("https://api.panoramax.xyz/api/search",["bbox":bbox,"limit":"4"]) as? [String:Any]
        for f in (j?["features"] as? [[String:Any]] ?? []).prefix(4) {
            guard let assets=f["assets"] as? [String:[String:Any]],let asset=assets["sd"] ?? assets["thumb"] ?? assets["hd"],let href=asset["href"] as? String,let url=URL(string:href),url.scheme=="https" else{continue}
            let props=f["properties"] as? [String:Any] ?? [:],date=String((props["datetime"] as? String ?? "data não informada").prefix(10))
            let license=props["license"] as? String ?? "consulte a licença da imagem"
            choose("Rua fotografada · "+date){[weak self] in self?.work{[weak self] in
                let file=try await MegaNetwork70.shared.asset(url,ext:"jpg",maxBytes:5_000_000)
                guard let self else{return};self.scene(try MegaGeometry70.photograph(file));self.present("Panoramax · "+date+" · "+license+". Fotografia histórica; não é transmissão ao vivo.")
            }}
        }
        present(choices.isEmpty ? "Não encontrei imagens Panoramax nessa região. A cobertura varia por cidade.":"Fotografias próximas disponíveis. Panoramax; autoria e licença pertencem a cada imagem.")
    }
    func nature() async throws {
        let p=try await coordinate()
        let j=try await json("https://api.inaturalist.org/v1/observations/species_counts",["lat":"\(p.latitude)","lng":"\(p.longitude)","radius":"5","quality_grade":"research","per_page":"6"],ttl:86400) as? [String:Any]
        let rows=j?["results"] as? [[String:Any]] ?? []
        let lines=rows.compactMap{r->String? in guard let taxon=r["taxon"] as? [String:Any] else{return nil};return (taxon["preferred_common_name"] as? String ?? taxon["name"] as? String ?? "Espécie")+" · \(r["count"] as? Int ?? 0) registros"}
        present(lines.isEmpty ? "Sem registros suficientes nessa região.":"Registros históricos em 5 km:\n"+lines.joined(separator:"\n")+"\nNão confirma a presença atual nem identifica pela câmera.")
    }
    func books(_ query:String) async throws {
        let isISBN=query.replacingOccurrences(of:"-",with:"").allSatisfy{$0.isNumber || $0=="X"} && query.count>=10
        let j=try await json("https://openlibrary.org/search.json",[isISBN ? "isbn":"q":query,"limit":"5","fields":"key,title,author_name,first_publish_year,isbn"],ttl:86400) as? [String:Any]
        for row in j?["docs"] as? [[String:Any]] ?? [] {
            let title=row["title"] as? String ?? "Livro",author=(row["author_name"] as? [String])?.first ?? "Autor não informado",year=row["first_publish_year"] as? Int
            choose(title){[weak self] in self?.present(title+"\n"+author+"\nPrimeira publicação: "+(year.map(String.init) ?? "não informada")+"\nOpen Library")}
        }
        present(choices.isEmpty ? "Nenhum livro encontrado.":"Open Library · escolha um livro. Diga buscar livro seguido do título ou ISBN.")
    }
    func chargers() async throws {
        let key=MegaSecrets70.read("ocm")
        guard !key.isEmpty else{present("Cadastre sua chave gratuita Open Charge Map na configuração do Mega Kit.");return}
        let p=try await coordinate()
        let rows=try await json("https://api.openchargemap.io/v3/poi/",["output":"json","latitude":"\(p.latitude)","longitude":"\(p.longitude)","distance":"15","distanceunit":"KM","maxresults":"6","compact":"true","verbose":"false"],ttl:3600,headers:["X-API-Key":key]) as? [[String:Any]] ?? []
        let lines=rows.compactMap{r->String? in guard let a=r["AddressInfo"] as? [String:Any] else{return nil};let title=a["Title"] as? String ?? "Carregador",distance=a["Distance"] as? Double ?? 0;return title+String(format:" · %.1f km",distance)}
        present(lines.isEmpty ? "Nenhum carregador encontrado em 15 km.":lines.joined(separator:"\n")+"\nOpen Charge Map. Ocupação e funcionamento não são garantidos em tempo real.")
    }
    func marine() async throws {
        let p=try await coordinate()
        let j=try await json("https://marine-api.open-meteo.com/v1/marine",["latitude":"\(p.latitude)","longitude":"\(p.longitude)","current":"wave_height,wave_direction,wave_period,sea_surface_temperature","cell_selection":"sea"],ttl:1800) as? [String:Any]
        guard let c=j?["current"] as? [String:Any],let wave=c["wave_height"] as? Double else{throw MegaError70.message("Sem previsão marítima disponível para essa posição.")}
        let direction=c["wave_direction"] as? Double ?? 0,period=c["wave_period"] as? Double ?? 0,temp=c["sea_surface_temperature"] as? Double
        present(String(format:"Ondas: %.1f m · direção %.0f° · período %.1f s",wave,direction,period)+(temp.map{String(format:"\nÁgua: %.1f °C",$0)} ?? "")+"\nPrevisão regional Open-Meteo; não é medição local da praia.")
    }
    func radar() async throws {
        let p=try await coordinate()
        let j=try await json("https://api.rainviewer.com/public/weather-maps.json",ttl:600) as? [String:Any]
        let frames=(j?["radar"] as? [String:Any])?["past"] as? [[String:Any]] ?? []
        guard let host=j?["host"] as? String,let h=URL(string:host),h.scheme=="https",h.host?.hasSuffix("rainviewer.com")==true else{throw MegaError70.message("Radar sem origem válida.")}
        let z=7,n=pow(2.0,Double(z)),lat=min(85,max(-85,p.latitude)) * .pi/180
        let x=Int((p.longitude+180)/360*n),y=Int((1-log(tan(lat)+1/cos(lat)) / .pi)/2*n)
        for f in frames.suffix(3) {
            guard let path=f["path"] as? String,path.hasPrefix("/v2/radar/"),let time=f["time"] as? Double,let url=URL(string:host+path+"/256/\(z)/\(x)/\(y)/2/1_1.png") else{continue}
            let label=Date(timeIntervalSince1970:time).formatted(date:.omitted,time:.shortened)
            choose("Radar · "+label){[weak self] in self?.work{[weak self] in
                let file=try await MegaNetwork70.shared.asset(url,ext:"png",maxBytes:1_000_000)
                guard let self else{return};self.scene(try MegaGeometry70.photograph(file));self.present("Radar observado às "+label+" · RainViewer. Azul indica precipitação onde houver cobertura. Sem previsão futura.")
            }}
        }
        present(choices.isEmpty ? "Sem quadros de radar disponíveis.":"Radar recente da sua região, zoom 7. Fonte RainViewer; uso pessoal/educacional. Escolha um horário.")
    }
    func radio(_ query:String) async throws {
        // Bootstrap via one documented server, discover mirrors for subsequent requests.
        var hosts=["de1.api.radio-browser.info","de2.api.radio-browser.info"]
        if let mirrors=try? await json("https://de1.api.radio-browser.info/json/servers",ttl:86400) as? [[String:Any]] {
            let valid=mirrors.compactMap{$0["name"] as? String}.filter{$0.hasSuffix(".api.radio-browser.info") && !$0.contains("/")}
            if !valid.isEmpty {hosts=Array(valid.prefix(4))}
        }
        var stations:[[String:Any]]=[]
        for host in hosts {
            do {stations=try await json("https://"+host+"/json/stations/search",["name":query,"limit":"6","hidebroken":"true","order":"votes","reverse":"true"],ttl:3600) as? [[String:Any]] ?? [];break} catch {try Task.checkCancellation()}
        }
        for row in stations {
            guard let name=row["name"] as? String,let raw=row["url_resolved"] as? String,let url=URL(string:raw),url.scheme=="https" else{continue}
            choose(name){[weak self] in self?.startRadio(url,name:name)}
        }
        present(choices.isEmpty ? "Nenhuma rádio HTTPS encontrada. Tente outro nome.":"Escolha uma rádio. Radio Browser; o streaming consome internet.")
    }
    func wled() async throws {
        guard let base=MegaNetwork70.localBase(MegaSecrets70.read("wled")) else{present("Configure o endereço local do seu controlador WLED. Exemplo: http://192.168.15.20");return}
        let j=try await json(base.appendingPathComponent("json/info").absoluteString,ttl:15) as? [String:Any]
        let name=j?["name"] as? String ?? "WLED"
        present(name+" conectado. Escolha uma ação explícita; não há sincronização automática com o PC.")
        for (label,body) in [("Ligar",["on":true] as [String:Any]),("Desligar",["on":false]),("Ciano 30%",["on":true,"bri":77,"seg":[["col":[[0,180,255]],"fx":0]]]),("Âmbar 30%",["on":true,"bri":77,"seg":[["col":[[255,80,5]],"fx":0]]])] {
            choose(label){[weak self] in self?.confirm(label){[weak self] in self?.work{[weak self] in
                _=try await self?.json(base.appendingPathComponent("json/state").absoluteString,ttl:0,body:body);self?.present("WLED confirmou: "+label)
            }}}
        }
    }
    func home() async throws {
        guard let base=MegaNetwork70.localBase(MegaSecrets70.read("home")),!MegaSecrets70.read("homeToken").isEmpty else{present("Configure o endereço local e o token pessoal do Home Assistant.");return}
        let headers=["Authorization":"Bearer "+MegaSecrets70.read("homeToken")]
        let rows=try await json(base.appendingPathComponent("api/states").absoluteString,ttl:5,headers:headers) as? [[String:Any]] ?? []
        for row in rows.prefix(300) {
            guard let id=row["entity_id"] as? String,["light.","switch.","fan."].contains(where:{id.hasPrefix($0)}) else{continue}
            let a=row["attributes"] as? [String:Any],name=a?["friendly_name"] as? String ?? id,state=row["state"] as? String ?? "desconhecido"
            guard choices.count<8 else{break}
            choose(name+" · "+state){[weak self] in self?.confirm("Alternar "+name){[weak self] in self?.work{[weak self] in
                let domain=String(id.split(separator:".")[0])
                _=try await self?.json(base.appendingPathComponent("api/services/\(domain)/"+(state=="on" ? "turn_off":"turn_on")).absoluteString,ttl:0,headers:headers,body:["entity_id":id])
                self?.open(.home)
            }}}
        }
        present(choices.isEmpty ? "Sem luzes, tomadas ou ventiladores compatíveis.":"Estado recebido do Home Assistant. Ações físicas pedem confirmação. Painel projetado na sua frente.")
    }
    func confirm(_ label:String,_ action:@escaping @MainActor ()->Void) {
        choices=[];confirming=true;present("Confirmar: "+label+"? Diga confirmar ação do kit ou escolha Confirmar.")
        choose("Confirmar"){[weak self] in self?.confirming=false;action()};choose("Cancelar"){[weak self] in self?.confirming=false;self?.choices=[];self?.present("Ação cancelada.")}
    }
    func series(_ query:String) async throws {
        let rows=try await json("https://api.tvmaze.com/search/shows",["q":query],ttl:86400) as? [[String:Any]] ?? []
        for row in rows.prefix(6) {
            guard let show=row["show"] as? [String:Any],let id=show["id"] as? Int,let name=show["name"] as? String else{continue}
            choose(name){[weak self] in self?.work{[weak self] in
                guard let self else{return}
                let j=try await self.json("https://api.tvmaze.com/shows/\(id)",["embed":"nextepisode"],ttl:3600) as? [String:Any]
                let embedded=j?["_embedded"] as? [String:Any],next=embedded?["nextepisode"] as? [String:Any]
                self.present(name+"\n"+(next.map{"Próximo: "+($0["name"] as? String ?? "Episódio")+" · "+($0["airdate"] as? String ?? "data não informada")} ?? "Próximo episódio sem data cadastrada.")+"\nTVmaze · CC BY-SA. Informações; não inclui reprodução dos episódios.")
            }}
        }
        present(choices.isEmpty ? "Nenhuma série encontrada.":"TVmaze · escolha uma série. Diga buscar série seguido do nome.")
    }
    func solar() async throws {
        let key=MegaSecrets70.read("nasa"),end=Date(),start=end.addingTimeInterval(-7*86400),formatter=DateFormatter();formatter.dateFormat="yyyy-MM-dd";formatter.timeZone=TimeZone(secondsFromGMT:0)
        let period=["startDate":formatter.string(from:start),"endDate":formatter.string(from:end)]
        let response:Any
        do {response=try await json("https://ccmc.gsfc.nasa.gov/DONKI/WS/get/FLR",period,ttl:3600)}
        catch {
            guard !key.isEmpty else{throw error}
            response=try await json("https://api.nasa.gov/DONKI/FLR",period.merging(["api_key":key]){$1},ttl:3600)
        }
        let rows=response as? [[String:Any]] ?? []
        let lines=rows.suffix(5).map{($0["classType"] as? String ?? "Evento")+" · "+($0["peakTime"] as? String ?? "horário não informado")}
        present("Erupções solares cadastradas nos últimos sete dias:\n"+(lines.isEmpty ? "Nenhum evento retornado.":lines.joined(separator:"\n"))+"\nNASA DONKI / CCMC · serviço público. Horários em UTC.")
    }
}
