import AVFoundation
import Combine
import CryptoKit
import Foundation
import Photos
import UIKit

@MainActor final class VideoLibrary69: ObservableObject {
    @Published private(set) var latest: VideoJob69?
    @Published private(set) var localURL: URL?
    @Published private(set) var notice=""
    var requestChunk: ((String,Int)->Void)?
    private var jobs:[String:VideoJob69]=[:]
    private var transfer:(id:String,total:Int,sha:String,offset:Int,url:URL)?
    private var file:FileHandle?
    private var waiting=false
    private var lastRequest=Date.distantPast
    private var timeout:Task<Void,Never>?
    private var attempts=0
    private var saving=Set<String>()
    private var root:URL {
        FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("GeneratedVideos69",isDirectory:true)
    }
    private var downloads:[String:String] { UserDefaults.standard.dictionary(forKey:"jarvis.video69.downloads") as? [String:String] ?? [:] }
    private var saved:Set<String> { Set(UserDefaults.standard.stringArray(forKey:"jarvis.video69.photos") ?? []) }

    func receive(_ value:[String:Any]) {
        guard let job=VideoJob69(value) else {return}
        jobs[job.id]=job
        if latest==nil || latest?.id==job.id || job.createdAt>(latest?.createdAt ?? 0) {
            if latest?.id != job.id {localURL=nil}
            latest=job
        }
        if let hash=job.sha256,downloads[job.id]==hash {
            let url=root.appendingPathComponent(job.id+".mp4")
            if FileManager.default.fileExists(atPath:url.path) {
                if latest?.id==job.id {localURL=url}
                if job.finished {saveToPhotos(job.id,url:url)}
                return
            }
        }
        guard job.finished,job.bytes != nil,job.sha256 != nil,UIApplication.shared.applicationState == .active else {return}
        if transfer==nil {begin(job)}
        else if transfer?.id==job.id, !waiting || Date().timeIntervalSince(lastRequest)>35 {next()}
    }
    func becameActive() {
        for job in jobs.values where job.finished {receiveJobAgain(job)}
        if transfer != nil {waiting=false;next()}
    }
    private func receiveJobAgain(_ job:VideoJob69) {
        if let hash=job.sha256,downloads[job.id]==hash {saveToPhotos(job.id,url:root.appendingPathComponent(job.id+".mp4"))}
        else if transfer==nil {begin(job)}
    }
    private func begin(_ job:VideoJob69) {
        guard let total=job.bytes,let hash=job.sha256 else {return}
        do {
            try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
            let url=root.appendingPathComponent(job.id+".part")
            // An incomplete transfer restarts safely after process termination.
            try Data().write(to:url,options:.atomic)
            file=try FileHandle(forWritingTo:url)
            transfer=(job.id,total,hash,0,url);waiting=false;attempts=0
            notice="Baixando o vídeo para este iPhone…";next()
        }catch {notice="Não consegui criar o arquivo do vídeo neste iPhone."}
    }
    private func next() {
        guard let transfer,UIApplication.shared.applicationState == .active else {return}
        timeout?.cancel()
        waiting=true;lastRequest=Date();requestChunk?(transfer.id,transfer.offset)
        timeout=Task { [weak self] in
            try? await Task.sleep(for:.seconds(60))
            guard !Task.isCancelled,let self,self.waiting,self.transfer?.id==transfer.id,self.transfer?.offset==transfer.offset else {return}
            self.waiting=false;self.attempts+=1
            if self.attempts<3 {self.next()} else {self.notice="Download pausado. Retomo ao reconectar o Jarvis."}
        }
    }
    func disconnected() {waiting=false;timeout?.cancel()}
    func chunk(_ value:[String:Any]) async {
        guard var current=transfer,let id=value["id"] as? String,id.lowercased()==current.id,
              let offset=value["offset"] as? Int,let total=value["total"] as? Int,total==current.total,
              let sha=value["sha256"] as? String,sha==current.sha,
              let encoded=value["part"] as? String,encoded.count<=256000,
              let data=Data(base64Encoded:encoded),
              VideoTransfer69.valid(offset:offset,total:total,count:data.count,expected:current.offset) else {return}
        do {
            try file?.write(contentsOf:data);current.offset+=data.count;transfer=current;waiting=false;attempts=0;timeout?.cancel()
            if current.offset<current.total {next();return}
            try file?.close();file=nil
            let source=current.url,hash=current.sha
            let valid=await Task.detached(priority:.utility) { ()->Bool in
                guard let input=try? FileHandle(forReadingFrom:source) else {return false}
                defer {try? input.close()}
                var digest=SHA256()
                do {while let part=try input.read(upToCount:1024*1024),!part.isEmpty {digest.update(data:part)}} catch {return false}
                return digest.finalize().map {String(format:"%02x",$0)}.joined()==hash
            }.value
            guard valid else {transfer=nil;notice="O vídeo chegou incompleto. Vou buscar novamente ao reconectar.";return}
            let destination=root.appendingPathComponent(current.id+".mp4")
            if FileManager.default.fileExists(atPath:destination.path) {try FileManager.default.removeItem(at:destination)}
            try FileManager.default.moveItem(at:source,to:destination)
            var index=downloads;index[current.id]=current.sha
            UserDefaults.standard.set(index,forKey:"jarvis.video69.downloads")
            transfer=nil
            if latest?.id==current.id {localURL=destination}
            notice="Vídeo salvo no Jarvis.";UISound69.shared.play(.success)
            saveToPhotos(current.id,url:destination)
            if let job=jobs.values.first(where:{$0.finished && downloads[$0.id] != $0.sha256}) {begin(job)}
        }catch {try? file?.close();file=nil;transfer=nil;waiting=false;notice="A transferência parou. Retomo ao reconectar."}
    }
    func saveToPhotos(_ id:String,url:URL) {
        guard !saved.contains(id),!saving.contains(id),UIApplication.shared.applicationState == .active,
              FileManager.default.fileExists(atPath:url.path) else {return}
        saving.insert(id)
        Task {
            defer {saving.remove(id)}
            var authorization=PHPhotoLibrary.authorizationStatus(for:.addOnly)
            if authorization == .notDetermined {authorization=await PHPhotoLibrary.requestAuthorization(for:.addOnly)}
            guard authorization == .authorized || authorization == .limited else {
                notice="Vídeo salvo no Jarvis. Autorize adicionar a Fotos para salvar na galeria.";return
            }
            do {
                try await PHPhotoLibrary.shared().performChanges {
                    PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL:url)
                }
                var ids=saved;ids.insert(id)
                UserDefaults.standard.set(Array(ids),forKey:"jarvis.video69.photos")
                notice="Salvo automaticamente no Fotos."
            }catch {notice="O vídeo está no Jarvis; o Fotos não confirmou a cópia."}
        }
    }
}
