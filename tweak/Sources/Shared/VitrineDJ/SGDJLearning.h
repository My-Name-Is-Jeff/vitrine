// What Vitrine DJ learned, kept and at hand: the history file (SGDJNotebook.h), read once in the background when the DJ is first needed, and what is made of
// it (SGDJTaste.h). What the listener said of it is stored with the DJ's memory. Nothing of it leaves the phone. Main queue.
#import <UIKit/UIKit.h>
#import "SGDJTaste.h"

#define SGKeyVitrineDJLearns @"spotifyglass.vitrineDJ.learns"   // on until switched off

void SGDJLearningBegin(void (^ready)(void));   // `ready` may be nil, and runs at once when the file was read
SGDJTaste *SGDJTasteNow(void);                 // nil until it was
NSString *SGDJOutput(void);                    // where the sound goes, as AVAudioSession's port type
// Writes it down and learns from it, unless the switch is off.
void SGDJLearn(SGDJNote *note);
NSDictionary<NSString *, NSDictionary *> *SGDJTold(void);   // as SGDJToldAlso has it
void SGDJTell(NSString *subject, NSString *name, SGDJWord word);
void SGDJForget(NSString *subject);            // what was learned and what was said
void SGDJForgetAll(void);
void SGDJLearningFlush(void);

// The DJ's memory (VitrineDJ.x), a dictionary under SGKeyVitrineDJMemory.
NSDictionary *SGDJKept(void);
void SGDJKeep(NSDictionary<NSString *, id> *changes);   // NSNull takes a key out

// The page of it (SGDJLearnedPage.m).
UIViewController *SGDJLearnedPage(void);
