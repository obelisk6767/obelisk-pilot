"""Export BalatroNet inference weights or golden decisions from its Python environment."""

import argparse
import sys

import torch
from balatronet.model import BalatroNet, ModelConfig


def weights(model, step, stream):
    cfg = model.cfg
    values = {"table": model._embed_table()}
    for name, param in model.named_parameters():
        if not name.startswith(("ids.", "static_prior.", "aux_head.", "val_dist.")):
            values[name] = param

    def line(*args):
        stream.write((" ".join(map(str, args)) + "\n").encode("ascii"))

    line("PILOT1", step, cfg.d_model, cfg.n_heads, cfg.n_layers, len(values))
    for name, t in values.items():
        line(name, *t.shape)
    for t in values.values():
        if not torch.isfinite(t).all():
            raise ValueError("Cannot export non-finite model parameters")
        stream.write(t.detach().numpy().astype("<f4", copy=False).tobytes())


def array(xs):
    return "{" + ",".join(map(str, xs)) + "}"


def vectors(model, count):
    """Serialize real simulator trajectories, with one-based playable indices."""
    from balatronet.env_wrapper import VectorBalatroEnv

    env = VectorBalatroEnv(1, threads=1, max_free_moves=4, seed=127)
    b = env.reset([("b_red", 8, "PILOT123")])
    one = torch.ones(1)
    zero = torch.zeros(1)
    print("return {")
    for _ in range(count):
        obs = b.to_torch(torch.device("cpu"))
        out = model.act(obs, one, one, zero, zero, greedy=True)
        index = out["act_idx"].item()
        mask = out["card_mask"].item()
        print("{index=%d, mask=%d, obs={" % (index + 1, mask))
        print(
            "cond=%s, extra=%s, forced=%d,"
            % (array(b.cond[0]), array(b.global_extra[0]), int(b.forced_card[0]) + 1)
        )
        print("tokens={")
        for t in b.tok_mask[0].nonzero()[0]:
            print(
                "{%d,%d,%s,%s}," % (t, b.tok_type[0, t], array(b.tok_ids[0, t]), array(b.tok_num[0, t]))
            )
        print("},meta={")
        for t in b.hand_meta[0]:
            print(array(t[:2]) + ",")
        print("},actions={")
        for a in b.act_mask[0].nonzero()[0]:
            print(
                array(
                    [
                        b.act_verb[0, a] - 419,
                        b.act_src[0, a],
                        b.act_aux[0, a],
                        *b.act_s2_meta[0, a, 1:],
                        b.act_s2_cards[0, a],
                    ]
                )
                + ","
            )
        print("}}},")
        b, _ = env.step(out["act_idx"].numpy(), out["card_mask"].numpy())
    print("}")


@torch.inference_mode()
def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("checkpoint")
    parser.add_argument("--vectors", type=int, default=0)
    parser.add_argument("--online", action="store_true")
    args = parser.parse_args()
    torch.set_num_threads(1)
    ckpt = torch.load(args.checkpoint, map_location="cpu", weights_only=True)
    model = BalatroNet(ModelConfig.from_dict(ckpt["model_config"]))
    model.load_state_dict(ckpt["model_state_dict" if args.online else "ema_state_dict"])
    model.eval()
    if args.vectors:
        vectors(model, args.vectors)
    else:
        weights(model, ckpt["update"], sys.stdout.buffer)


if __name__ == "__main__":
    main()
