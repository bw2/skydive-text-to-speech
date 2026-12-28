# Third-party components

This repository contains only the project's own code. The installer downloads the components below, and each has its own license.

| Component | Used for | License |
| --- | --- | --- |
| [Kokoro](https://pypi.org/project/kokoro/0.9.4/), [Misaki](https://pypi.org/project/misaki/0.9.4/) and [Transformers](https://pypi.org/project/transformers/4.57.6/) | Speech | Apache 2.0 |
| [Kokoro-82M](https://huggingface.co/hexgrad/Kokoro-82M/tree/f3ff3571791e39611d31c381e3a41a3af07b4987) | Speech model and voices | Apache 2.0 for the model, according to its documentation. Terms for individual voices were not checked separately. |
| [phonemizer-fork](https://pypi.org/project/phonemizer-fork/3.3.2/) | Pronunciation | GPL 3.0 or later |
| [espeakng-loader](https://pypi.org/project/espeakng-loader/0.2.4/), which includes [eSpeak NG](https://github.com/espeak-ng/espeak-ng) | Pronunciation | The package does not state a license. See eSpeak NG for its terms, including the GPL. |
| [num2words](https://pypi.org/project/num2words/0.5.6/) | Reading numbers | LGPL 2.1 or later |
| [PyTorch](https://pypi.org/project/torch/), [NumPy](https://pypi.org/project/numpy/) and others | Running the model | Various. See each package. |

[requirements.txt](requirements.txt) lists every Python package.
