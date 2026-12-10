import Foundation

protocol WatcherEventSink: AnyObject {
    func receive(record: ChangeRecord)
    func receiveNoise(_ noise: NoiseCount)
}
