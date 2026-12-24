#!/usr/bin/env python3
"""Small pieces of source for each rule of scripts/check-mistakes.py, and how many mistakes it finds in them. Run by scripts/check.sh."""
import importlib.util
import pathlib
import sys
import tempfile

sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location('mistakes', pathlib.Path(__file__).resolve().parent.parent / 'check-mistakes.py')
mistakes = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mistakes)

PIECES = {}
# --- weak
PIECES['weak'] = [
    ('__weak P *w = self; go(^{ P *me = w; me->_a = 1; });', 1),
    ('__weak P *w = self; go(^{ P *me = w; SGLog(@"%@", me); me->_a = 1; });', 1),
    ('__weak P *w = self; go(^{ P *me = w; if (busy()) [me rest]; if (!me->_a) [me go]; });', 1),
    ('P *o = self.owner; o->_a = 1;', 1),
    ('__weak P *w = self; go(^{ P *me = w; if (!me) return; me->_a = 1; });', 0),
    ('__weak P *w = self; go(^{ P *me = w; if (!me || me.done) return; me->_a = 1; });', 0),
    ('__weak P *w = self; go(^{ P *me = w; if (![me isOn]) return; me->_a = 1; });', 0),
    ('__weak P *w = self; go(^{ P *me = w; if (me) { me->_a = 1; } });', 0),
    ('P *item = other; P *x = item; x->_a = 3;', 0),
]
# --- end

wrong = 0
with tempfile.TemporaryDirectory() as folder:
    path = pathlib.Path(folder) / 'T.m'
    for name, pieces in PIECES.items():
        rule = getattr(mistakes, name)
        for code, count in pieces:
            path.write_text('@interface P\n@property (nonatomic, weak) P *owner;\n@end\n@implementation P\n'
                            '- (void)a {\n    __weak P *item = self;\n}\n- (void)b {\n    ' + code + '\n}\n@end\n', encoding='utf-8')
            source = mistakes.Source(path, 'T.m')
            found = len(list(rule(source, {'Known'}) if name == 'english' else rule(source)))
            if found != count:
                print(f'{name}: {found} found and not {count} in: {code}', file=sys.stderr)
                wrong += 1
sys.exit(1 if wrong else 0)
