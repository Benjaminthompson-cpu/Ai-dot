import Combine
import Foundation
import Speech
import AVFoundation

@MainActor final class VoiceInput:ObservableObject {
    @Published var active=false
    @Published var partial=""
    @Published var finished=""
    @Published var error=""
    private let engine=AVAudioEngine()
    private var request:SFSpeechAudioBufferRecognitionRequest?
    private var task:SFSpeechRecognitionTask?
    private var ticket=UUID()
    private var wakeMode=false
    private var tapInstalled=false
    func start(wake:Bool=false){
        guard !active else{return}
        guard ProcessInfo.processInfo.thermalState == .nominal else{error="Wait for normal device temperature.";return}
        error="";partial="";finished="";wakeMode=wake;let id=UUID();ticket=id
        SFSpeechRecognizer.requestAuthorization{[weak self] auth in
            DispatchQueue.main.async{
                guard let self,self.ticket==id else{return}
                guard auth == .authorized else{self.error="Speech permission declined.";return}
                AVAudioSession.sharedInstance().requestRecordPermission{ok in DispatchQueue.main.async{
                    guard self.ticket==id else{return}
                    if ok{self.begin(id,wake:wake)}else{self.error="Microphone permission declined."}
                }}
            }
        }
    }
    private func begin(_ id:UUID,wake:Bool) {
        guard ProcessInfo.processInfo.thermalState == .nominal,let recognizer=SFSpeechRecognizer(locale:Locale(identifier:"en_GB")),recognizer.isAvailable,recognizer.supportsOnDeviceRecognition else{error="On-device speech recognition is unavailable.";return}
        do{
            try AVAudioSession.sharedInstance().setCategory(.record,mode:.measurement,options:[])
            try AVAudioSession.sharedInstance().setActive(true)
            let r=SFSpeechAudioBufferRecognitionRequest();r.requiresOnDeviceRecognition=true;r.shouldReportPartialResults=true;request=r
            let node=engine.inputNode;let format=node.outputFormat(forBus:0)
            guard format.sampleRate>0,format.channelCount>0 else{throw NSError(domain:"Voice",code:1)}
            node.installTap(onBus:0,bufferSize:1024,format:format){buffer,_ in r.append(buffer)};tapInstalled=true
            engine.prepare();try engine.start();active=true
            task=recognizer.recognitionTask(with:r){[weak self] result,err in
                DispatchQueue.main.async{
                    guard let self,self.ticket==id,self.active else{return}
                    if ProcessInfo.processInfo.thermalState != .nominal {self.stop();self.error="Microphone stopped: temperature changed.";return}
                    if let result{
                        self.partial=result.bestTranscription.formattedString
                        if result.isFinal {self.complete(wake:wake)}
                    }else if err != nil{self.stop();self.error="Speech session ended."}
                }
            }
            DispatchQueue.main.asyncAfter(deadline:.now()+20){[weak self] in if let self,self.ticket==id,self.active{self.complete(wake:wake)}}
        }catch{stop();self.error="Microphone could not start."}
    }
    private func complete(wake:Bool){
        var value=partial.trimmingCharacters(in:.whitespacesAndNewlines)
        if wake {
            guard value.lowercased().hasPrefix("hey dot") else{stop();error="Wake phrase not heard.";return}
            value=String(value.dropFirst(7)).trimmingCharacters(in:.whitespacesAndNewlines.union(.punctuationCharacters))
        }
        stop();finished=value
    }
    func finish(){if active{complete(wake:wakeMode)}else{stop()}}
    func stop(){
        ticket=UUID();active=false
        engine.stop();if tapInstalled{engine.inputNode.removeTap(onBus:0);tapInstalled=false}
        request?.endAudio();task?.cancel();task=nil;request=nil
        try? AVAudioSession.sharedInstance().setActive(false,options:[.notifyOthersOnDeactivation])
    }
}
