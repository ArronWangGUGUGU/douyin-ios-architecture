#!/bin/sh
# Build a local Objective-C sender and Swift host. No Kotlin toolchain required.
set -eu
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cd "$work"

cat > Events.h <<'OBJC'
#import <Foundation/Foundation.h>
NS_ASSUME_NONNULL_BEGIN
void emitCreated(NSObject *sender, NSString *eventID, id origin);
NS_ASSUME_NONNULL_END
OBJC

cat > Events.m <<'OBJC'
#import "Events.h"
void emitCreated(NSObject *sender, NSString *eventID, id origin) {
    [NSNotificationCenter.defaultCenter postNotificationName:@"StudyTaskCreated"
        object:sender userInfo:@{@"id": eventID, @"origin": origin}];
}
OBJC

cat > Host.swift <<'SWIFT'
import Foundation

final class Host: NSObject {
    private let created = Notification.Name("StudyTaskCreated")
    private var active = false
    private var generation = 0
    private var seen = Set<String>()
    private var pending: [() -> Void] = []
    private(set) var received = 0
    private(set) var routes: [String] = []

    func attach(_ sender: NSObject) {
        precondition(Thread.isMainThread)
        guard !active else { return }
        generation += 1
        active = true
        NotificationCenter.default.addObserver(self, selector: #selector(receive(_:)),
                                               name: created, object: sender)
    }

    @objc private func receive(_ note: Notification) {
        precondition(Thread.isMainThread)
        received += 1
        guard active, let id = note.userInfo?["id"] as? String, !id.isEmpty,
              let origin = note.userInfo?["origin"] as? String,
              ["search", "detail"].contains(origin) else { return }
        let token = generation
        pending.append { [weak self] in
            guard let self, self.active, self.generation == token,
                  self.seen.insert(id).inserted else { return }
            self.routes.append(origin + "/" + id)
        }
    }

    func detach() {
        precondition(Thread.isMainThread)
        NotificationCenter.default.removeObserver(self, name: created, object: nil)
        active = false
        generation += 1
    }

    func drain() {
        let jobs = pending
        pending.removeAll()
        jobs.forEach { $0() }
    }
}

let host = Host()
let source = NSObject()
let other = NSObject()
emitCreated(source, "before", "search")
host.attach(source)
host.attach(source)
emitCreated(other, "foreign", "search")
emitCreated(source, "x", NSNumber(value: 17))
emitCreated(source, "a", "search")
emitCreated(source, "a", "search")
precondition(host.received == 3)
host.drain()
precondition(host.routes == ["search/a"])
emitCreated(source, "b", "detail")
host.detach()
emitCreated(source, "detached", "search")
host.attach(source)
host.drain()
precondition(host.routes == ["search/a"])
emitCreated(source, "b", "detail")
emitCreated(source, "a", "search")
host.drain()
precondition(host.received == 6 && host.routes == ["search/a", "detail/b"])
host.detach()
print("PASS: received", host.received, "committed", host.routes)
SWIFT

xcrun clang -fobjc-arc -c Events.m -o Events.o
xcrun swiftc -import-objc-header Events.h Host.swift Events.o -framework Foundation -o host
./host
